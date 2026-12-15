import Foundation

// This plate is authored by hand, not copied or derived from the renderer.
// pixels.py implements a separate alpha/geometry oracle for its dimensions,
// two emitter clocks, partial masks and source orders.
let canvas = Rect(minX:0,minY:0,maxX:160,maxY:96)
let sourceFrames = [0,3,6,9,12,18,23]

func rectangle(_ name:String, _ color:String, _ order:Int, _ box:Rect,
               _ alpha:Double = 1, visible:Bool = true) -> Layer {
    let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(box))])
    var l = Layer(name:name,kind:.vector,order:order,visible:visible,art:art,bounds:art.bounds)
    l.anim.opacity.setKey(time:0,value:alpha)
    return l
}

func emitter(_ name:String, _ color:String, _ order:Int, radius:Double,
             origin:[Vec2], opacity:Double, final:Double, stampOpacity:Double, drift:Double,
             stroke:Bool = false) -> Layer {
    let art = VectorArt(shapes:[VectorShape(fillHex:color,strokeHex:stroke ? "#9354C1B3" : nil,
                                            strokeWidth:stroke ? 6 : 0,
                                            commands:Shapes.circle(center:.zero,r:radius),opacity:stampOpacity)])
    var settings = ParticleSettings.named("confetti",canvas:Vec2(160,96))
    // The visible circle is neither the default confetti shape nor its color.
    settings.count = origin.count
    settings.seed = 53
    settings.scatterPoints = origin
    settings.sizeMin = 1
    settings.sizeMax = 1
    settings.twinkle = false
    settings.spin = 45
    settings.drift = Vec2(drift,0)
    var row = Layer(name:name,kind:.particle,order:order,art:art,bounds:art.bounds,particle:settings)
    row.anim.opacity.setKey(time:0,value:opacity,easing:.linear)
    row.anim.opacity.setKey(time:1,value:final,easing:.linear)
    return row
}

func fixture(_ variant:String,directRaw:Bool) throws -> Project {
    var p = Project(name:"Locked matte oracle " + variant)
    p.canvasWidth = 160; p.canvasHeight = 96
    p.fps = 24; p.duration = 1; p.transparentBackground = true
    let window = rectangle("Raw emitter window","#000000",0,.init(minX:37,minY:29,maxX:119,maxY:72),visible:false)
    let aWindow = rectangle("Raw group A window","#000000",1,.init(minX:42,minY:18,maxX:89,maxY:79),visible:false)
    let bWindow = rectangle("Raw group B window","#000000",2,.init(minX:17,minY:39,maxX:143,maxY:91),visible:false)
    let grains = emitter("Glassy grains","#1BE9AA",3,radius:13,origin:[Vec2(48,42),Vec2(60,42)],
                         opacity:0.50,final:0.74,stampOpacity:0.60,drift:24,stroke:variant == "outline")
    let stripe = rectangle("Geometric stripe","#F2591A",4,.init(minX:72,minY:40,maxX:105,maxY:56),0.30)
    let wall = rectangle("Second stage","#F78219",5,canvas,0.92)
    let receiver = ["direct","routed"].contains(variant) ?
        emitter("Opaque-blue recipient","#2C72FF",6,radius:30,origin:[Vec2(52,48),Vec2(79,48)],
                opacity:0.52,final:0.52,stampOpacity:0.72,drift:12) :
        rectangle("Carmine recipient","#E43D36",6,canvas,0.87)
    p.layers = [window,aWindow,bWindow,grains,stripe,wall,receiver]
    let a = try GroupCompositeEdit.create(name:"Detached first alpha",members:[grains.id,stripe.id],in:&p)
    let b = try GroupCompositeEdit.create(name:"Nested second alpha",members:[a,wall.id],in:&p)
    try GroupCompositeEdit.apply(target:a,isolate:true,blend:.normal,opacity:0.82,at:0,in:&p)
    try GroupCompositeEdit.apply(target:b,isolate:true,blend:.normal,opacity:0.90,at:0,in:&p)
    try MaskStackEdit.apply(.set(target:a,entries:[.init(source:aWindow.id,opacity:0.79)]),in:&p)
    try MaskStackEdit.apply(.set(target:b,entries:[.init(source:bWindow.id,opacity:0.86)]),in:&p)
    try GroupCompositeEdit.routeMask(target:b,policy:MemberMask(seed:.hide,rules:[
        .init(child:a,role:.compositeAddHidden)
    ]),in:&p)
    if directRaw {
        try MaskStackEdit.apply(.set(target:grains.id,entries:[.init(source:window.id,opacity:0.90)]),in:&p)
    }
    if variant == "routed" {
        let group = try GroupCompositeEdit.create(name:"Routed blue receiver",members:[b,receiver.id],in:&p)
        try GroupCompositeEdit.apply(target:group,isolate:true,blend:.normal,opacity:0.91,at:0,in:&p)
        try GroupCompositeEdit.routeMask(target:group,policy:MemberMask(seed:.hide,rules:[
            .init(child:b,role:.compositeAddHidden)
        ]),in:&p)
    } else {
        try MaskStackEdit.apply(.set(target:receiver.id,entries:[
            .init(source:b,inverted:variant == "inverse",opacity:0.95,composited:true)
        ]),in:&p)
    }
    p.layers[p.layerIndex(a)!].visible = false
    p.layers[p.layerIndex(b)!].visible = false
    let graph = try CompositeMaskGraph.plan(p)
    precondition(graph.order == [a,b] && graph.members[a]?.contains(grains.id) == true)
    precondition(graph.layers[receiver.id]?.maskStencils.first?.source == b)
    return p
}


enum Gate: Error { case accepted(String) }
func reject(_ label:String, _ change:() throws -> Void) throws {
    do {
        try change()
        throw Gate.accepted(label)
    } catch is CompositeMaskGraph.Problem {
        // These are graph admission limits, not export failures after
        // committing an unrenderable document.
    }
}

func checks() throws -> Int {
    var gates = 0
    var p = Project(name:"Use of source while raw mask is attached")
    p.canvasWidth = 160; p.canvasHeight = 96
    let raw = rectangle("Raw","#000000",0,canvas,visible:false)
    let grains = emitter("Grains","#1BE9AA",1,radius:13,origin:[Vec2(48,42),Vec2(60,42)],
                         opacity:0.50,final:0.74,stampOpacity:0.60,drift:24)
    let helper = rectangle("Other child","#114488",2,canvas,visible:false)
    let picture = rectangle("Picture","#E43D36",3,canvas,0.87)
    p.layers = [raw,grains,helper,picture]
    let outside = p
    try reject("standalone raw mask") {
        try MaskStackEdit.apply(.set(target:grains.id,entries:[.init(source:raw.id)]),in:&p)
    }
    precondition(p == outside)
    gates += 1
    let group = try GroupCompositeEdit.create(name:"Composed",members:[grains.id,helper.id],in:&p)
    try GroupCompositeEdit.apply(target:group,isolate:true,blend:.normal,opacity:1,at:0,in:&p)
    try MaskStackEdit.apply(.set(target:picture.id,entries:[.init(source:group,composited:true)]),in:&p)
    try MaskStackEdit.apply(.set(target:grains.id,entries:[.init(source:raw.id)]),in:&p)
    let beforeClear = p
    try reject("clear strands a raw-only emitter") {
        try MaskStackEdit.apply(.clear(target:picture.id),in:&p)
    }
    precondition(p == beforeClear)
    gates += 1
    let index = p.layerIndex(grains.id)!
    var shadow = LayerEffects()
    shadow.shadow = true
    let mutations: [(String,(inout Layer) -> Void)] = [
        ("bound stamp", { $0.boundBoneIDs = [UUID()] }),
        ("effects", { $0.effects = shadow }),
        ("procedural capacity exceeded", { $0.particle?.scatterPoints = nil; $0.particle?.count = 257 })
    ]
    for (label,change) in mutations {
        var proposed = p
        change(&proposed.layers[index])
        try reject(label) { _ = try CompositeMaskGraph.plan(proposed) }
        gates += 1
    }
    // Painted points still determine work when a saved procedural count does
    // not match, for example after entering painted scatter mode.
    let reference = Pose(project:p,time:0.125).particleTransforms[grains.id]
    p.layers[index].particle?.count = 256
    let plan = try CompositeMaskGraph.plan(p)
    precondition(plan.particleLayers == [grains.id])
    precondition(Pose(project:p,time:0.125).particleTransforms[grains.id] == reference &&
                 reference?.count == 2)
    gates += 1

    // One emitter is sampled on stage and in each detached alpha definition
    // that owns it, even behind closed scene eyes.
    var nested = try fixture("plain",directRaw:true)
    let nestedPlan = try CompositeMaskGraph.plan(nested)
    let addingTo = nestedPlan.order[0]
    func appendDense(_ n:Int, into project:inout Project) {
        var layer = grains
        layer.id = UUID()
        layer.name = "Dense \(n)"
        layer.order = project.layers.first(where: { $0.name == "Glassy grains" })!.order
        layer.parentID = addingTo
        layer.particle?.scatterPoints = nil
        layer.particle?.count = 256
        project.layers.append(layer)
        project.layers[project.layerIndex(addingTo)!].childIDs.append(layer.id)
    }
    appendDense(1,into:&nested); appendDense(2,into:&nested)
    let nearCap = try CompositeMaskGraph.plan(nested)
    precondition(nearCap.particleLayers.count == 3)
    appendDense(3,into:&nested)
    try reject("scene plus two detached views exceed aggregate stamp capacity") {
        _ = try CompositeMaskGraph.plan(nested)
    }
    return gates + 2
}
let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let mode = ProcessInfo.processInfo.environment["PARTICLE_MATTE_MODE"]
if mode != "source-no-raw" { print("PASS \(try checks()) independently authored atomic/particle-work capacity checks") }
let variants = mode == "source" || mode == "source-no-raw" ? ["plain","inverse"] : ["plain","inverse","direct","routed","outline"]
for variant in variants {
    do {
        let authored = try fixture(variant,directRaw:mode != "source-no-raw")
        let pack = out.appendingPathComponent(variant + ".animuse-pack")
        try ProjectPack.save(authored,audioURL:nil,to:pack)
        let project = try ProjectPack.load(Data(contentsOf:pack)).0
        precondition(project == authored,"archive edited or lost a mask or particle channel")
        try StandaloneSVG.check(project)
        let checked = try CompositeMaskGraph.plan(project)
        precondition(checked.particleLayers.count == (["direct","routed"].contains(variant) ? 2 : 1))
        let html = HTMExport.encode(project:project,audio:nil,options:.init(everySourceFrame:true))
        precondition(!html.isEmpty && html.contains("MatteArt"),"web delivery rejected a valid composed particle document")
        try Data(html.utf8).write(to:out.appendingPathComponent(variant + ".html"))
        for f in sourceFrames {
            let bytes = try StandaloneSVG.encode(project,time:project.frameClock.seconds(f))
            try bytes.write(to:out.appendingPathComponent(variant + "-\(f).svg"))
        }
    } catch {
        FileHandle.standardError.write(Data(("REJECT " + variant + " " + String(reflecting:error) + "\n").utf8))
        exit(1)
    }
}
print("PASS \(variants.count) editable archive/reopen and formal native delivery entries; \(variants.count * sourceFrames.count) static frames")
