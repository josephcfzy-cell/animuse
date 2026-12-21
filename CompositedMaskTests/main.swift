import Foundation

var checks = 0
func expect(_ ok:@autoclosure () -> Bool, _ detail:String) {
    checks += 1
    if !ok() { fatalError(detail) }
}

func fixture() throws -> (Project,UUID,UUID,UUID,UUID,UUID) {
    var project = Project(name:"已合成的透明源")
    project.canvasWidth = 160; project.canvasHeight = 96
    project.fps = 24; project.duration = 1; project.transparentBackground = true

    func rect(_ name:String, _ color:String, _ order:Int, _ box:Rect,
              _ opacity:Double = 1, visible:Bool = true) -> Layer {
        let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(box))])
        var layer = Layer(name:name,kind:.vector,order:order,visible:visible,art:art,bounds:art.bounds)
        layer.anim.opacity.setKey(time:0,value:opacity)
        return layer
    }
    let bounds = Rect(minX:0,minY:0,maxX:160,maxY:96)
    let rawA = rect("裁掉右下角","#000000",0,.init(minX:16,minY:8,maxX:140,maxY:72),visible:false)
    let rawB = rect("裁掉顶端","#000000",1,.init(minX:10,minY:24,maxX:147,maxY:88),visible:false)
    var left = rect("会动的半透明轮廓","#33FF99",2,.init(minX:20,minY:16,maxX:78,maxY:66),0.6)
    left.anim.x.setKey(time:0,value:0,easing:.linear)
    left.anim.x.setKey(time:0.5,value:16)
    let right = rect("另一半透明轮廓","#0000FF",3,.init(minX:48,minY:32,maxX:104,maxY:82),0.4)
    var fx = rect("只有阴影覆盖指定像素","#33FF99",4,.init(minX:113,minY:30,maxX:121,maxY:50))
    var shadow = LayerEffects()
    shadow.shadow = true; shadow.shadowBlur = 0
    shadow.shadowOffset = Vec2(14,0); shadow.shadowColorHex = "#000000FF"
    fx.effects = shadow
    let middle = rect("第二组合成接收层","#0070FF",5,bounds,0.9)
    let cover = rect("只有这层应发光","#FF0000",9,bounds,0.75)
    project.layers = [rawA,rawB,left,right,fx,middle,cover]
    let first = try GroupCompositeEdit.create(name:"半透明合成 A",members:[left.id,right.id,fx.id],in:&project)
    let second = try GroupCompositeEdit.create(name:"使用 A 后再合成的 B",members:[first,middle.id],in:&project)
    try GroupCompositeEdit.apply(target:first,isolate:true,blend:.multiply,opacity:0.5,at:0,in:&project)
    try GroupCompositeEdit.apply(target:second,isolate:true,blend:.overlay,opacity:0.8,at:0,in:&project)
    try MaskStackEdit.apply(.set(target:first,entries:[.init(source:rawA.id,opacity:0.8)]),in:&project)
    try MaskStackEdit.apply(.set(target:second,entries:[.init(source:rawB.id,opacity:0.75)]),in:&project)
    try GroupCompositeEdit.routeMask(target:second,policy:MemberMask(seed:.hide,rules:[
        .init(child:first,role:.compositeAddHidden)
    ]),in:&project)
    // Both groups are hidden in the scene. Matte source alpha remains
    // meaningful; neither the ancestor eye nor its attenuation gets
    // applied early to a nested source.
    project.layers[project.layerIndex(first)!].visible = false
    project.layers[project.layerIndex(second)!].visible = false

    return (project,first,second,cover.id,middle.id,left.id)
 }
let output = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let (original,a,b,cover,middle,left) = try fixture()

let legacy = try ProjectFile.decode(JSONEncoder().encode(original))
expect(legacy == original,"membership alpha flag and old stacks roundtrip")
let graph = try CompositeMaskGraph.plan(original)
expect(graph.order == [a],"an embedded source is already visible to plan")
expect(graph.members[a]?.contains(left) == true,"nested vector member captured")
expect(GroupCompositeEdit.memberSourceIDs(in:original).contains(left),"hidden process assets stay resident")
let layer = graph.layers[left]!
let pose = Pose(project:original,time:0.25)
expect(!pose.isVisible(layer),"the authored and routed eyes are hidden")
expect(abs(pose.compositeMatteOpacity(layer,within:a,resolvedLayers:graph.layers)-0.6)<1e-12,
       "a detached root samples its own child opacity")
expect(abs(pose.compositeMatteOpacity(graph.layers[a]!,within:a,resolvedLayers:graph.layers)-0.5)<1e-12,
       "the hidden root's own authored opacity applies once")
expect(pose.compositeMatteOpacity(graph.layers[a]!,within:b,resolvedLayers:graph.layers)==0,
       "matte-only child is not double drawn as a member of its recipient")
expect(graph.layers[middle]?.maskStencils.count == 1 &&
       graph.layers[middle]?.maskStencils[0].source == a &&
       graph.layers[middle]?.maskStencils[0].composited == true,
       "a composed child takes one alpha input, not a raw union")

for (label,op,invert,grow) in [("plain",MaskStencil.Operation.add,false,false),
                              ("inverse",.add,true,false),("subtract",.subtract,false,false),
                              ("grow",.add,false,true)] {
    var project = original
    try MaskStackEdit.apply(.set(target:cover,entries:[
        .init(source:b,operation:op,inverted:invert,opacity:0.9,expandPixel:grow ? true : nil,composited:true)
    ]),in:&project)
    let copy = try ProjectFile.decode(JSONEncoder().encode(project))
    expect(copy == project,"\(label) local project roundtrip")
    let graph = try CompositeMaskGraph.plan(copy)
    expect(graph.order == [a,b],"\(label) topology stable and dependencies first")
    expect(graph.members[b]?.isSuperset(of:Set([a,b,middle,left])) == true,"\(label) input subtree complete")
    let h = HTMExport.encode(project:copy,audio:nil,options:.init(everySourceFrame:true))
    expect(!h.isEmpty && h.contains("cm0") && h.contains("MatteArt"),"\(label) animated live alpha definitions")
    try Data(h.utf8).write(to:output.appendingPathComponent(label+".html"))
    for f in [0,6,12] {
        let t = copy.frameClock.seconds(f)
        let image = try StandaloneSVG.encode(copy,time:t)
        expect(!image.isEmpty,"\(label) exported frame \(f)")
        try image.write(to:output.appendingPathComponent(label+"-\(f).svg"))
    }
    if label == "plain" {
        let package = output.appendingPathComponent("Nested.animuse-pack")
        try ProjectPack.save(copy,audioURL:nil,to:package)
        let restored = try ProjectPack.load(Data(contentsOf:package)).0
        expect(restored == copy,"canonical project pack restores source references and flags")
        var draft = copy
        do {
            try MaskStackEdit.apply(.set(target:a,entries:[.init(source:b,composited:true)]),in:&draft)
            fatalError("cycle accepted")
        } catch CompositeMaskGraph.Problem.cycle { expect(draft == copy,"indirect graph cycle fails atomically") }
        do {
            try MaskStackEdit.apply(.set(target:middle,entries:[.init(source:b,composited:true)]),in:&draft)
            fatalError("subtree self-dependency accepted")
        } catch CompositeMaskGraph.Problem.cycle { expect(draft == copy,"consumer inside its own source fails atomically") }
        do {
            try MaskStackEdit.apply(.set(target:cover,entries:[.init(source:b,excludeStrokes:true,composited:true)]),in:&draft)
            fatalError("cannot remove whole-group outline faithfully")
        } catch MaskStackEdit.Problem.fillOnly { expect(draft == copy,"reject unsupported group stroke exclusion") }
        draft.camera.multiplane = MultiplaneCamera()
        draft.camera.multiplane?.enabled = true
        draft.camera.multiplane?.photoDefocus = PhotographicDefocus(focalMM:50,fNumber:4,sensorMM:36)
        do {
            _ = try CompositeMaskGraph.plan(draft)
            fatalError("unsupported depth accepted")
        } catch CompositeMaskGraph.Problem.depth { expect(true,"unsupported depth fails closed") }
        expect(HTMExport.encode(project:draft,audio:nil).isEmpty,"unsupported depth never silently draws an unmasked picture")
    }
}

func particleFanout() throws {
    var p = Project(name:"Portable mask fanout")
    p.fps = 24; p.duration = 1; p.canvasWidth = 160; p.canvasHeight = 96
    let paint = VectorArt(shapes:[VectorShape(fillHex:"#CC5500",commands:Shapes.circle(center:.zero,r:3))])
    func layer(_ name:String,_ order:Int) -> Layer {
        Layer(name:name,kind:.vector,order:order,art:paint,bounds:paint.bounds)
    }
    var settings = ParticleSettings()
    settings.count = 128; settings.twinkle = false; settings.areaW = 160; settings.areaH = 96
    let particle = Layer(name:"Ordinary authored emitter",kind:.particle,order:0,art:paint,bounds:paint.bounds,particle:settings)
    let helper = layer("Other child",1)
    p.layers = [particle,helper]
    let native = try GroupCompositeEdit.create(name:"Isolated particle source",members:[particle.id,helper.id],in:&p)
    var source = native
    for index in 1...3 {
        let first = p.maxOrder + 1
        let siblings = (0..<8).map { layer("Receiver \(index):\($0)",first+$0) }
        p.layers += siblings
        let parent = try GroupCompositeEdit.create(name:"Repeated matte \(index)",members:siblings.map(\.id),in:&p)
        for row in siblings {
            try MaskStackEdit.apply(.set(target:row.id,entries:[.init(source:source,composited:true)]),in:&p)
        }
        source = parent
    }
    let result = layer("Final receiver",p.maxOrder+1)
    p.layers.append(result)
    try MaskStackEdit.apply(.set(target:result.id,entries:[.init(source:source,composited:true)]),in:&p)
    let plan = try CompositeMaskGraph.plan(p)
    expect(plan.order.count == 4 && plan.order.first == native &&
           plan.particleLayers == [particle.id],"native DAG work stays bounded, independently scheduled by four unique sources")
    do {
        try CompositeMaskGraph.checkPortableParticleWork(plan)
        fatalError("expanded repeated web/SVG particle sources were not bounded")
    } catch CompositeMaskGraph.Problem.portableParticleBudget {
        expect(true,"mobile portable path checks actual expanded references")
    }
    expect(HTMExport.encode(project:p,audio:nil,options:.init(everySourceFrame:true)).isEmpty,
           "HTML never emits an unmasked or unbounded fallback")
    do {
        _ = try StandaloneSVG.encode(p,time:0)
        fatalError("standalone SVG ignored expanded reference bound")
    } catch CompositeMaskGraph.Problem.portableParticleBudget {
        expect(true,"standalone SVG refuses pathological expansion before frame sampling")
    }
}
try particleFanout()

// Editable text contributes its actual glyph alpha to a composed source.
// Keep a transparent child to exercise ordinary group ownership.
do {
    var p = Project(name:"Animated title matte")
    p.canvasWidth = 160; p.canvasHeight = 96; p.duration = 1; p.fps = 24
    p.transparentBackground = true
    let bounds = Rect(minX:0,minY:0,maxX:160,maxY:96)
    let textBounds = Rect(minX:12,minY:8,maxX:100,maxY:72)
    var title = Layer(name:"Editable title",kind:.text,order:0,pivot:textBounds.center,bounds:textBounds,
                      text:TextSpec(text:"HI",fontSize:56,colorHex:"#FFFFFF"))
    title.anim.x.setKey(time:0,value:0,easing:.linear)
    title.anim.x.setKey(time:0.5,value:28,easing:.linear)
    title.anim.opacity.setKey(time:0,value:0.75)
    let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.rect(bounds))])
    let blank = Layer(name:"Hidden helper",kind:.vector,order:1,visible:false,art:art,bounds:bounds)
    let plate = Layer(name:"Red fill",kind:.vector,order:2,art:art,bounds:bounds)
    p.layers = [title,blank,plate]
    let group = try GroupCompositeEdit.create(name:"Title alpha",members:[title.id,blank.id],in:&p)
    p.layers[p.layerIndex(group)!].visible = false
    try MaskStackEdit.apply(.set(target:plate.id,entries:[.init(source:group,composited:true)]),in:&p)
    let plan = try CompositeMaskGraph.plan(p)
    expect(plan.order == [group] && plan.members[group]?.contains(title.id) == true,"text is a live matte member")
    expect(GroupCompositeEdit.memberSourceIDs(in:p).contains(title.id),"hidden source text stays resident")
    let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
    expect(reopened == p,"editable title and motion survive save")
    for frame in [0,12] {
        let svg = try StandaloneSVG.encode(p,time:Double(frame)/24)
        let xml = String(decoding:svg,as:UTF8.self)
        expect(xml.contains(">HI</text>") && xml.contains("matte0"),"glyphs included in SVG matte")
        try svg.write(to:output.appendingPathComponent("title-\(frame).svg"))
    }
    let html = HTMExport.encode(project:p,audio:nil,options:.init(everySourceFrame:true))
    expect(html.contains(">HI</text>") && html.contains("MatteArt"),"editable text alpha in animated HTML")
    try Data(html.utf8).write(to:output.appendingPathComponent("title.html"))
    for pinhole in [false,true] {
        var projected = p
        projected.camera.multiplane = MultiplaneCamera(aperture:0,perspective:0.8)
        if pinhole { projected.camera.multiplane?.camera3D = Camera3D() }
        do {
            _ = try CompositeMaskGraph.plan(projected)
            fatalError("projected text was accepted")
        } catch CompositeMaskGraph.Problem.projectedText {
            expect(true,"a text source reports its exact restriction for both projections")
        }
    }
    for invalid in [TextSpec(text:"A\nB"),TextSpec(text:"WRAP",boxWidth:36)] {
        var draft = p
        draft.layers[draft.layerIndex(title.id)!].text = invalid
        do {
            _ = try CompositeMaskGraph.plan(draft)
            fatalError("unsupported text layout was accepted")
        } catch CompositeMaskGraph.Problem.child { expect(true,"unsupported text layout fails closed") }
    }
}
try Projected.run(output:output) { expect($0,$1) }
print("PASS \(checks) composed-mask host checks: scope-local opacity, ordered live DAG, variance, cycle/unsafe-space refusal, archive, SVG and HTML made")
