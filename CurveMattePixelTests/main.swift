import Foundation

let width = 176.0, height = 104.0, lastFrame = 30
let canvas = Rect(minX:0,minY:0,maxX:width,maxY:height)
let frames = [0,2,3,6,9,11,12,14,15,19,24,26,29]

func rect(_ name:String,_ box:Rect,_ order:Int,color:String = "#DD4839",
          alpha:Double = 1,visible:Bool = true) -> Layer {
    let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(box))])
    var l = Layer(name:name,kind:.vector,order:order,visible:visible,art:art,bounds:art.bounds)
    l.anim.opacity.setKey(time:0,value:alpha)
    return l
}

func make(_ name:String) throws -> (Project,UUID,[UUID]) {
    let quadratic = name == "quadratic"
    let receiving = name == "receiving"
    var p = Project(name:"Analytic curve alpha " + name)
    p.canvasWidth = width; p.canvasHeight = height
    if quadratic { try p.setFrameRate(numerator:24_000,denominator:1001) }
    else { p.fps = 24 }
    let clock = p.frameClock
    p.duration = clock.seconds(lastFrame)
    p.transparentBackground = true
    let guideCommands: [PathCommand] = quadratic ?
        [.move(Vec2(134,57)),.quad(control:Vec2(86,5),to:Vec2(38,57))] :
        [.move(Vec2(136,38)),.line(Vec2(40,38))]
    let guideArt = VectorArt(shapes:[VectorShape(fillHex:"#00000000",strokeHex:"#FFFF00",
                                                strokeWidth:2,commands:guideCommands)])
    var guide = Layer(name:"Hidden motion rail",kind:.vector,order:0,visible:false,
                      art:guideArt,pivot:guideArt.bounds.center,bounds:guideArt.bounds)
    guide.anim.y.setKey(time:0,value:0,easing:.linear)
    guide.anim.y.setKey(time:clock.seconds(lastFrame),value:quadratic ? 7.5 : 15,easing:.linear)
    if !quadratic {
        for (f,s) in [(0,1.0),(9,1),(12,0),(15,1)] {
            guide.anim.scaleX.setKey(time:clock.seconds(f),value:s,easing:.linear)
        }
    }
    func sprite(_ index:Int) -> Layer {
        let color = receiving ? "#248CFF" : (index == 0 ? "#20E0A9" : "#B56CFA")
        let center = Vec2(11,-7) // Native pivot, not SVG origin, is the rail attachment.
        let art = VectorArt(shapes:[VectorShape(fillHex:color,
            commands:Shapes.circle(center:center,r:index == 0 ? 16 : 13),opacity:index == 0 ? 0.75 : 0.60)])
        var row = Layer(name:"Authored sprite " + String(index),kind:.vector,order:index+1,
                        visible:false,art:art,pivot:center,bounds:art.bounds)
        row.anim.y.setKey(time:0,value:4,easing:.linear)
        row.anim.y.setKey(time:clock.seconds(24),value:22,easing:.linear)
        row.anim.opacity.setKey(time:0,value:index == 0 ? 0.45 : 0.62,easing:.linear)
        row.anim.opacity.setKey(time:clock.seconds(24),value:index == 0 ? 0.93 : 0.86,easing:.linear)
        return row
    }
    let a = sprite(0), b = sprite(1)
    p.layers = [guide,a,b]
    var design = CurveParticles.Recipe(total:quadratic ? 3 : 5,ordered:true,
                                       shift:quadratic ? -1 : 2,interval:quadratic ? 4 : 3,
                                       tangent:!quadratic)
    design.velocity = Vec2(quadratic ? -12 : 12,0)
    design.gravity = Vec2(0,48)
    design.lifetime = quadratic ? 9 : 8
    let bankName = try CurveParticles.create(guide:guide.id,artwork:[b.id,a.id],recipe:design,in:&p)
    let bank = p.layers.first { $0.name == bankName }!.id
    let emitters = p.sortedLayers.filter { $0.parentID == bank && $0.kind == .particle }.map(\.id)
    precondition(emitters.count == 2)
    try GroupCompositeEdit.apply(target:bank,isolate:true,blend:.normal,opacity:0.79,at:0,in:&p)
    let bankIndex = p.layerIndex(bank)!
    p.layers[bankIndex].anim.x.setKey(time:0,value:0,easing:.linear)
    p.layers[bankIndex].anim.x.setKey(time:clock.seconds(lastFrame),value:7.5,easing:.linear)
    if receiving {
        let stencil = rect("Blue grain visible window",Rect(minX:49,minY:35,maxX:123,maxY:76),p.maxOrder+1,
                           alpha:0.82,visible:true)
        let helper = rect("Hidden source sibling",canvas,p.maxOrder+2,visible:false)
        p.layers += [stencil,helper]
        let group = try GroupCompositeEdit.create(name:"Blue receiver source",members:[stencil.id,helper.id],in:&p)
        try GroupCompositeEdit.apply(target:group,isolate:true,blend:.normal,opacity:0.88,at:0,in:&p)
        p.layers[p.layerIndex(group)!].visible = false
        for id in emitters {
            try MaskStackEdit.apply(.set(target:id,entries:[.init(source:group,opacity:0.85,composited:true)]),in:&p)
        }
    } else {
        let raw = rect("World crop",Rect(minX:32,minY:37,maxX:140,maxY:78),p.maxOrder+1,color:"#000000",visible:false)
        let plate = rect("Intermediate silhouette",canvas,p.maxOrder+2,alpha:0.91)
        let target = rect("Carmine proof",canvas,p.maxOrder+3,alpha:0.86)
        p.layers += [raw,plate,target]
        let next = try GroupCompositeEdit.create(name:"Second-stage absolute matte",members:[bank,plate.id],in:&p)
        try GroupCompositeEdit.apply(target:next,isolate:true,blend:.normal,opacity:0.87,at:0,in:&p)
        try MaskStackEdit.apply(.set(target:next,entries:[.init(source:raw.id,opacity:0.88)]),in:&p)
        try GroupCompositeEdit.routeMask(target:next,policy:MemberMask(seed:.hide,rules:[
            .init(child:bank,role:.compositeAddHidden)
        ]),in:&p)
        try MaskStackEdit.apply(.set(target:target.id,entries:[
            .init(source:next,inverted:name == "quadratic",opacity:0.93,composited:true)
        ]),in:&p)
        p.layers[p.layerIndex(next)!].visible = false
        p.layers[p.layerIndex(bank)!].visible = false
    }
    return (p,bank,emitters)
}

func expected(_ label:String,slot:Int,frame:Int) -> (Vec2,Double) {
    let q = label == "quadratic"
    let held = frame - frame % (q ? 4 : 3)
    let age = max(0,held-slot*(q ? -1 : 2)) % (q ? 9 : 8)
    let dt = Double(age) * (q ? 1001/24000.0 : 1/24.0)
    let x0 = (q ? 134.0 : 136) - Double(slot) * (q ? 48 : 24)
    let y0 = q ? (slot == 1 ? 31.0 : 57) : 38
    let x = x0 + Double(frame)*0.25 + (q ? -12 : 12)*dt
    let y = y0 + Double(held)*(q ? 0.25 : 0.5) + 24*dt*dt + Double(age)*(q ? 0.75 : -0.75)
    return (Vec2(x,y),slot%2 == 0 ? 0.45+0.02*Double(age) : 0.62+0.01*Double(age))
}


func longGuide(_ count:Int) -> VectorArt {
    let ends = (1..<count).map { PathCommand.line(Vec2(20 + 120*Double($0)/Double(count-1),51)) }
    return VectorArt(shapes:[VectorShape(fillHex:"#00000000",strokeHex:"#808080",strokeWidth:2,
                                        commands:[.move(Vec2(20,51))]+ends)])
}

func checkCurveLimits() throws -> Int {
    let (valid,bank,emitters) = try make("straight")
    let i = valid.layerIndex(bank)!
    let guide = valid.layers.first { $0.parentID == bank && $0.tags.contains(CurveParticles.guideTag) }!
    let g = valid.layerIndex(guide.id)!
    var count = 0

    func rejects(_ label:String, in draft:Project, budget:Bool = false) throws {
        do {
            _ = try CompositeMaskGraph.plan(draft)
            fatalError("accepted \(label)")
        } catch CompositeMaskGraph.Problem.particleBank where !budget {
            count += 1
        } catch CompositeMaskGraph.Problem.particleBudget where budget {
            count += 1
        }
    }

    var duplicate = valid
    var extra = guide
    extra.id = UUID()
    duplicate.layers[i].childIDs.append(extra.id)
    duplicate.layers.append(extra)
    try rejects("ambiguous real guide",in:duplicate)
    var lost = valid
    lost.layers[g].tags.removeAll { $0 == CurveParticles.guideTag }
    try rejects("missing rail",in:lost)
    var repeated = valid
    repeated.layers[repeated.layerIndex(emitters[1])!].particle!.curve!.slots = [0,3]
    try rejects("individually valid but duplicate bank slots",in:repeated)
    var divergent = valid
    divergent.layers[divergent.layerIndex(emitters[1])!].particle!.curve!.recipe.shift = 3
    try rejects("mixed per-emitter recipes",in:divergent)
    var excessive = valid
    excessive.layers[g].art = longGuide(513)
    try rejects("single oversized rail",in:excessive,budget:true)

    // Five independent eligible 512-command banks. Selecting the fifth
    // consumer exceeds the 2048-command budget without adding many particles.
    var dense = Project(name:"Guide work boundary")
    dense.canvasWidth = width; dense.canvasHeight = height; dense.fps = 24
    let art = longGuide(512)
    let origin = Layer(name:"Long source rail",kind:.vector,order:0,visible:false,
                       art:art,pivot:art.bounds.center,bounds:art.bounds)
    let stamp = rect("Hidden sprite",.init(minX:-6,minY:-6,maxX:6,maxY:6),1,visible:false)
    dense.layers = [origin,stamp]
    for k in 1...5 {
        let recipe = CurveParticles.Recipe(total:2,ordered:true,shift:0,interval:2,tangent:false)
        let title = try CurveParticles.create(guide:origin.id,artwork:[stamp.id],recipe:recipe,in:&dense)
        let id = dense.layers.first { $0.name == title }!.id
        try GroupCompositeEdit.apply(target:id,isolate:true,blend:.normal,opacity:1,at:0,in:&dense)
        let target = rect("Independent target \(k)",canvas,dense.maxOrder+10)
        dense.layers.append(target)
        let edit = MaskStackEdit.Edit.set(target:target.id,entries:[.init(source:id,composited:true)])
        if k<5 { try MaskStackEdit.apply(edit,in:&dense) }
        else {
            let before = dense
            do {
                try MaskStackEdit.apply(edit,in:&dense)
                fatalError("accepted a fifth 512-command guide")
            } catch CompositeMaskGraph.Problem.particleBudget {
                precondition(dense == before,"rejected authoring modified the original")
                count += 1
            }
        }
    }
    let under = try CompositeMaskGraph.plan(dense)
    precondition(under.order.count == 4 && under.particleLayers.count == 4)
    return count+1
}
let output = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let baseline = ProcessInfo.processInfo.environment["CURVE_MATTE_EXPECT_REJECT"] == "1"
var poseSamples = 0
for variant in ["straight","quadratic","receiving"] {
    do {
        let (source,_,emitters) = try make(variant)
        precondition(!baseline,"baseline unexpectedly admitted a curve particle matte")
        let pack = output.appendingPathComponent(variant + ".animuse-pack")
        try ProjectPack.save(source,audioURL:nil,to:pack)
        let opened = try ProjectPack.load(Data(contentsOf:pack)).0
        precondition(opened == source)
        let graph = try CompositeMaskGraph.plan(opened)
        precondition(graph.particleLayers == Set(emitters))
        try StandaloneSVG.check(opened)
        let html = HTMExport.encode(project:opened,audio:nil,options:.init(everySourceFrame:true))
        precondition(!html.isEmpty)
        try Data(html.utf8).write(to:output.appendingPathComponent(variant + ".html"))
        for f in frames.reversed() {
            let t = opened.frameClock.seconds(f)
            let pose = Pose(project:opened,time:t)
            for eid in emitters {
                let p = opened.layer(eid)!
                let slots = p.particle!.curve!.slots
                let instances = pose.particleTransforms[eid]!
                precondition(instances.count == slots.count)
                for (slot,sample) in zip(slots,instances) {
                    if variant != "quadratic" && (12...14).contains(f) {
                        precondition(sample.opacity == 0,"collapsed guide must keep invisible slots")
                    } else {
                        let (xy,alpha) = expected(variant,slot:slot,frame:f)
                        let position = (pose.layerTransform[eid]! * sample.transform).apply(p.pivot)
                        precondition(xy.distance(to:position)<0.035 && abs(alpha-sample.opacity)<1e-9,
                                     "\(variant) \(f) \(slot): expected \(xy) \(alpha), got \(position) \(sample.opacity)")
                    }
                    poseSamples += 1
                }
            }
            let svg = try StandaloneSVG.encode(opened,time:t)
            try svg.write(to:output.appendingPathComponent(variant + "-\(f).svg"))
        }
    } catch {
        if baseline, case CompositeMaskGraph.Problem.particle = error {
            print("PASS baseline rejects first curve emitter in composite alpha scope")
            exit(0)
        }
        throw error
    }
}
print("PASS \(poseSamples) independently located/weighted native curve slots, 3 reopened editable clips and \(frames.count*3) static frames")

if !baseline { print("PASS \(try checkCurveLimits()) local bank authenticity, budget and atomic edit boundaries") }
