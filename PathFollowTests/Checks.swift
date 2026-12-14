var checks = 0
func ck(_ ok: Bool, _ note: String, line: Int = #line) {
    guard ok else { fatalError("PathFollow \(line): \(note)") }
    checks += 1
}
func near(_ a: Vec2, _ b: Vec2, _ limit: Double = 1e-6, line: Int = #line) {
    ck(a.distance(to: b) <= limit, "\(a) != \(b)", line: line)
}
func refuse(_ src: Project, _ op: (inout Project) throws -> Void, line: Int = #line) {
    var draft = src
    do { try op(&draft); fatalError("expected refusal at \(line)") }
    catch { ck(draft == src, "refusal must be atomic", line: line) }
}
func shape(_ color: String, _ c: [PathCommand]) -> VectorShape { VectorShape(fillHex: color, commands: c) }
func drawing(_ name: String, _ shapes: [VectorShape], _ pivot: Vec2 = .zero, _ order: Int = 0) -> Layer {
    let art = VectorArt(shapes: shapes)
    return Layer(name: name, kind: .vector, order: order, art: art, pivot: pivot, bounds: art.bounds)
}
func bind(_ target: Layer, _ source: Layer, in p: inout Project, start: Double = 0, end: Double = 2,
          from: Double = 0, to: Double = 1, orient: Bool = true, offset: Double = 0,
          normal: Double = 0, shape: Int = 0, ease: Easing = .linear, bend: Bool = false) throws {
    try p.setPathFollow(target: target.id, guide: source.id, shape: shape, orientation: orient, offset: offset,
                        normal: normal, start: start, end: end, from: from, to: to, ease: ease, bend: bend)
}
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
func writeProof(_ project: Project, _ name: String) throws {
    let pack = out.appendingPathComponent(name + ".animuse-pack")
    try ProjectPack.save(project, audioURL: nil, to: pack)
    let result = try ProjectPack.load(Data(contentsOf: pack)).0
    ck(result == project, "editable project pack round trip")
    let svg = try StandaloneSVG.encode(result, time: 0)
    try svg.write(to: out.appendingPathComponent(name + ".svg"))
    let html = HTMExport.encode(project: result, audio: nil, options: .init(fps: result.fps))
    ck(html.contains("animuse-data") && html.utf8.count > 5000, "actual HTML export")
    try html.write(to: out.appendingPathComponent(name + ".html"), atomically: true, encoding: .utf8)
}
func baseProject() -> Project {
    var p = Project(name: "Path witness")
    p.canvasWidth = 320; p.canvasHeight = 180; p.duration = 2; p.fps = 24
    p.transparentBackground = false; p.backgroundHex = "#11192B"
    return p
}

let body = drawing("Pointer", [shape("#20D6B0", Shapes.circle(center: .zero, r: 8)),
                               shape("#FF9024", Shapes.circle(center: Vec2(15,0), r: 4))], .zero, 2)
let railA = drawing("Track", [shape("#234152", [.move(Vec2(38,52)), .line(Vec2(282,52))])])
let railB = drawing("Track", [shape("#234152", [.move(Vec2(38,122)), .line(Vec2(282,122))])])
func anchor(_ p: Project, _ l: Layer, _ time: Double) -> Vec2 {
    Pose(project: p, time: time).layerTransform[l.id]!.apply(l.pivot)
}
func force(_ p: Project, _ l: Layer, _ time: Double) -> Vec2 {
    Pose(project: p, time: time).layerTransform[l.id]!.applyVector(.unitX).normalized
}

func simple() throws -> Project {
    var p = baseProject(), rail = railA
    rail.visible = false
    try rail.keyVectorArt(railB.art!, at: 2, easing: .linear)
    p.layers = [body, rail]
    let original = p
    let vm = AppModel(); vm.project = p
    try vm.editPathFollow { try bind(body, rail, in: &$0) }
    ck(vm.history.undoStack.count == 1 && vm.pauses == 1 && vm.writes == 1, "manual action records single transaction")
    p = vm.project
    ck(p.layer(body.id)?.anim == body.anim && p.layer(rail.id) == rail, "does not bake motion or mutate guide")
    ck(vm.history.undo(current: p, time: 0)?.0 == original, "undo restores untouched source")
    ck(vm.history.redo(current: original, time: 0)?.0 == p, "redo entire path transaction")
    let index = AnimatedLayerIndex(p)
    ck(index.authored.contains(body.id) && index.listed.contains(rail.id), "visible in animation filter")
    let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
    ck(reopened == p, "project JSON round trip")
    for frame in (0...48).reversed() {
        let u = Double(frame) / 48
        near(anchor(reopened, body, u * 2), Vec2(38 + 244*u, 52 + 70*u))
        near(force(reopened, body, u * 2), .unitX)
    }
    var moved = p
    try moved.layers[1].keyVectorArt(railB.art!, at: 0, easing: .linear)
    near(anchor(moved, body, 0), Vec2(38,122))
    try moved.clearPathFollow(target: body.id)
    ck(moved.layers[0] == body, "unlink does not bake")
    try writeProof(p,"Path-Calibration")
    print("PASS live hidden point-animated rail: all 49 seeks; undo, redo, unlink, post-bind changes and project pack")
    return p
}
let animated = try simple()

func curve() throws {
    let a = Vec2(14,18), b = Vec2(310,190), c = Vec2(-58,116), d = Vec2(291,56)
    let loop = GuidePath(commands: [.move(a), .cubic(c1: b, c2: c, to: d)])!
    var exact = 0.0, points = [a], lengths = [0.0]
    for i in 1...16_384 {
        let t = Double(i) / 16_384, r = 1-t
        let first = a*(r*r*r) + b*(3*r*r*t)
        let q = first + c*(3*r*t*t) + d*(t*t*t)
        exact += q.distance(to: points.last!)
        points.append(q); lengths.append(exact)
    }
    ck(abs(exact-loop.total) < 0.15, "arc length near independent 16K reference")
    var worst = 0.0
    for i in 0...120 {
        let u = Double(i)/120
        let idx = lengths.firstIndex { $0 >= u*exact }!
        let x = loop.along(loop.total*u)
        worst = max(worst, points[idx].distance(to: x.position))
        ck(abs(x.direction.length-1)<1e-8, "unit tangent")
        ck(abs(loop.nearestFraction(to: x.position, around: u) - u) < 1e-7, "touch inverse projection")
    }
    ck(worst < 0.2, "subpixel position error against independent reference")
    let backtrack = GuidePath(commands: [.move(.zero),.cubic(c1:Vec2(220,0),c2:Vec2(-180,0),to:Vec2(40,0))])!
    ck(backtrack.total > 160,"collinear turns must not collapse")
    ck(GuidePath(commands: [.move(.zero),.move(.unitX),.line(.unitY)]) == nil, "no invented bridge")
    let closed = GuidePath(commands: Shapes.circle(center: .zero, r: 38))!
    let next = closed.along(1.003 * closed.total)
    ck(abs(closed.nearestFraction(to: next.position, around: 0.998) - 1.003) < 1e-7, "drag across lap")
    print("PASS 16,384-sample independent cubic check, maximum error \(worst) px; touch projection and closed seam")
}
try curve()

func controls() throws {
    var p = animated
    let initialKeys = p.layers[0].pathFollow!.progress.keys
    try p.editPathFollow(target: body.id, guide: railA.id, shape: 0, orientation: true,
                         offset: 90, normal: 8, bend: false, time: 0.5)
    ck(p.layers[0].pathFollow!.progress.keys == initialKeys, "mode edits preserve keys")
    near(force(p, body, 0.5), .unitY)
    near(anchor(p, body, 0.5), Vec2(99,77.5))
    p.layers[0].anim.x.setKey(time: 0, value: 7)
    p.layers[0].anim.y.setKey(time: 0, value: -5)
    near(anchor(p, body, 0.5), Vec2(106,72.5))
    p.fps = 120
    try p.keyPathProgress(target: body.id, time: 30.0/120, value: 0.9, ease: .linear)
    try p.keyPathProgress(target: body.id, time: 31.0/120, value: 0.6, ease: .easeInOut)
    ck(p.layers[0].pathFollow!.progress.keys.count == 4, "adjacent 120fps keys remain distinct")
    near(force(p, body, 30.0/120), -.unitY)
    near(force(p, body, 31.0/120), .unitY)
    let id = p.layers[0].pathFollow!.progress.keys[1].id
    try p.keyPathProgress(target: body.id,time: 30.0/120, value: 0.7, ease: .easeIn)
    ck(p.layers[0].pathFollow!.progress.keys[1].id == id, "replacement keeps stable ID")
    try p.removePathProgress(target: body.id, time: 30.0/120)
    try p.removePathProgress(target: body.id, time: 31.0/120)
    ck(p.layers[0].pathFollow!.progress.keys == initialKeys, "exact removals")
    try p.removePathProgress(target: body.id, time: 2)
    refuse(p) { try $0.removePathProgress(target: body.id,time: 0) }
    try p.clearPathFollow(target: body.id)
    try bind(body, railA, in: &p, from: 1, to: 0, orient: false)
    near(force(p, body, 0.6), .unitX)
    var reversed = p
    try reversed.editPathFollow(target: body.id, guide: railA.id, shape: 0, orientation: true,
                                offset: 0, normal: 0, bend: false, time: 0)
    near(force(reversed, body, 0.6), -.unitX)
    reversed.fps = 24
    try writeProof(reversed, "Path-Reverse")
    print("PASS fixed, reverse, side and rotation offsets, mode edits and adjacent 120-fps keys")
}
try controls()

func hierarchy() throws {
    var p = baseProject()
    let stage = Layer(name:"Rig group",kind:.group)
    let coaster = Layer(name:"Carrier",kind:.group, pivot:Vec2(8,7))
    var guide = railA, prop = body
    guide.parentID = stage.id; prop.parentID = coaster.id
    var root = stage
    root.anim.x.setKey(time:0,value:36)
    root.anim.rotation.setKey(time:0,value:90)
    p.layers = [prop,coaster,guide,root]
    try bind(coaster, guide, in:&p, start:0.5,end:1.5)
    near(anchor(p,coaster,0),Vec2(-16,38))
    near(anchor(p,coaster,1),Vec2(-16,160))
    near(anchor(p,prop,1),Vec2(-9,152))
    near(force(p,prop,1),.unitY)
    var chain = drawing("Nested control",[shape("#ABCDEF",[.move(.zero),.line(Vec2(20,0))])])
    chain.parentID=coaster.id
    p.layers.insert(chain,at:0)
    var second = body; second.id = UUID(); second.name="Companion"
    p.layers.append(second)
    try bind(second,chain,in:&p)
    near(anchor(p,second,1),Vec2(-9,162))
    var shuffled = p; shuffled.layers.reverse()
    ck(Pose(project:p,time:0.75).layerTransform == Pose(project:shuffled,time:0.75).layerTransform, "no array-order dependency")
    refuse(p) { try bind(root, prop, in:&$0) }
    refuse(p) { try bind(guide, second, in:&$0) }
    var saved = p
    saved.removeLayer(guide.id)
    ck(saved.layer(coaster.id)?.pathFollow == nil && saved.layer(second.id)?.pathFollow != nil,"delete only direct guide uses")
    try ProjectFile.validate(saved)
    var copied = baseProject()
    let folder = Layer(name:"Folder",kind:.group)
    guide = railA; guide.parentID=folder.id; prop.parentID=folder.id
    copied.layers=[folder,prop,guide]
    try bind(prop,guide,in:&copied)
    let clip=Clipboard.copyLayer(folder.id,from:copied,includeBones:false)
    let ids=Clipboard.paste(clip,into:&copied,layerOffset:Vec2(20,20))
    let follower=ids.compactMap { copied.layer($0) }.first { $0.name == body.name }!
    ck(ids.contains(follower.pathFollow!.guide) && follower.pathFollow!.guide != guide.id, "remap subtree guide")
    near(anchor(copied,follower,1),Vec2(180,72))
    try ProjectFile.validate(copied)
    var host=baseProject()
    let linked = try LinkedScenes.attach(source: animated,sourceID:"Source",hostID:"Output",to:&host)
    let map = host.linkedSceneList[0].layers
    ck(host.layer(map[body.id]!)!.pathFollow?.guide == map[railA.id], "link maps guide ID")
    refuse(host) { try $0.clearPathFollow(target: map[body.id]!) }
    var upstream=animated
    try upstream.keyPathProgress(target: body.id,time:1,value:0.8,ease:.linear)
    try LinkedScenes.refresh(linked,source:upstream,hostID:"Output",in:&host)
    near(anchor(host,host.layer(map[body.id]!)!,1),Vec2(233.2,87))
    refuse(baseProject()) { _ = try LinkedScenes.attach(source: animated,sourceID:"Source",sourceLayerID:body.id,hostID:"Output",to:&$0) }
    print("PASS ancestor and follower chains, seek order, cycle guards, deletion, paste and attached scene refresh")
}
try hierarchy()

func sources() throws {
    var base=baseProject()
    base.layers=[body,railA]
    try bind(body,railA,in:&base)
    var b=Bone(name:"Mover",head: .zero,length:10)
    b.anim.x.setKey(time:0,value:18); b.anim.rotation.setKey(time:0,value:90)
    var skinned=base
    skinned.bones=[b]; skinned.layers[1].boundBoneIDs=[b.id]; skinned.layers[1].bindingMode = .rigid
    near(anchor(skinned,body,1), Vec2(-34,160))
    var smart=base; smart.bones=[b]
    try smart.setSmartShape(layerID:railA.id,driver:b.id,angle:90,indices:[0,1],deltas:[Vec2(0,23),Vec2(0,23)])
    near(anchor(smart,body,1),Vec2(160,75))
    var curved=base
    try curved.setCurver(layerID:railA.id,index:0,start:Vec2(38,52),end:Vec2(282,52),
                         controls:[Vec2(38,52),Vec2(160,11),Vec2(282,52)],widths:[1,1,1],
                         compress:true,time:1)
    near(anchor(curved,body,1),Vec2(160,11),0.35)
    var cage=base
    cage.layers[1].bounds = Rect(center: Vec2(160,52),size:Vec2(244,100))
    try cage.setWarpCage(layerID:railA.id,columns:2,rows:2,vertex:4,offset:Vec2(0,27),time:1)
    near(anchor(cage,body,1),Vec2(160,79),0.35)
    var action=base
    var anim=LayerAnimation()
    anim.y.setKey(time:0,value:24)
    let clip=ActionClip(name:"Lift",duration:2,bones:[:],layers:[railA.id:anim])
    try action.storeAction(clip)
    try action.linkAction(clipID:clip.id,name:"Lift guide",start:0,duration:2,weight:1,repeats:1)
    near(anchor(action,body,1),Vec2(160,76))
    var reorder=base
    let extra = shape("#FFF9A1",Shapes.circle(center:Vec2(63,59),r:28))
    reorder.layers[1].art = VectorArt(shapes:railA.art!.shapes+[extra])
    try ShapeStackEdit.apply(layerID:railA.id,selection:[0],move:.front,in:&reorder)
    ck(reorder.layers[0].pathFollow?.shape == 1,"retain guide across shape reorder")
    near(anchor(reorder,body,1),Vec2(160,52))
    print("PASS source rigid skin, smart corrective, Curver, cage, action reference and shape-index remap")
}
try sources()

func ripple() throws {
    var base = animated
    try base.keyPathProgress(target: body.id,time:0,value:0,ease:.easeInOut)
    var extended = base
    try TimelineRipple.apply(atFrame:13,frames:5,in:&extended)
    for i in 0...53 {
        let old = i < 13 ? i : max(13,i-5)
        near(anchor(extended,body,Double(i)/24),anchor(base,body,Double(old)/24))
    }
    try TimelineRipple.apply(atFrame:13,frames:-5,in:&extended)
    for i in 0...48 { near(anchor(extended,body,Double(i)/24),anchor(base,body,Double(i)/24)) }
    var clipped = base
    try TimelineRipple.apply(atFrame:15,frames:-7,in:&clipped)
    for i in 0...41 {
        near(anchor(clipped,body,Double(i)/24),anchor(base,body,Double(i < 15 ? i : i+7)/24))
    }
    print("PASS nonlinear source and follower timelines preserve visible frames across insert, inverse cut and delete")
}
try ripple()

func guards() throws {
    var p = baseProject()
    p.layers=[body,railA]
    refuse(p) { try bind(body, body, in:&$0) }
    refuse(p) { try bind(body, railA, in:&$0, shape:-1) }
    refuse(p) { try bind(body, railA, in:&$0, to:1.1) }
    refuse(p) { try bind(body, railA, in:&$0, start:0.1,end:0.101) }
    refuse(p) { try bind(body, railA, in:&$0, end:.infinity) }
    refuse(p) { try bind(body, railA, in:&$0, normal:.nan) }
    refuse(p) { try bind(body, railA, in:&$0, orient:false, offset:10) }
    refuse(p) { try bind(body, railA, in:&$0, ease:.easeOutElastic) }
    refuse(p) { try bind(body, railA, in:&$0, orient:false, bend:true) }
    var malformed = p
    malformed.layers[1].art?.shapes[0].commands = [.move(.zero),.line(.zero)]
    refuse(malformed) { try bind(body, railA, in:&$0) }
    malformed = p
    malformed.layers[1].art?.shapes[0].commands = [.move(.zero),.line(.unitX),.move(Vec2(1,1)),.line(.unitY)]
    refuse(malformed) { try bind(body, railA, in:&$0) }
    refuse(animated) { try bind(body, railA,in:&$0) }
    refuse(animated) { try $0.keyPathProgress(target:body.id,time:0.5,value:-1,ease:.linear) }
    refuse(animated) { try $0.removePathProgress(target:body.id,time:0.9) }
    var bad = animated
    bad.layers[0].pathFollow?.guide = body.id
    refuse(bad) { _ = try ProjectFile.decode(JSONEncoder().encode($0)) }
    ck(Pose(project:bad,time:1).pathSamples.isEmpty,"invalid in-memory graph does not recurse")
    bad = animated
    bad.layers[0].pathFollow?.progress.keys.reverse()
    refuse(bad) { _ = try ProjectFile.decode(JSONEncoder().encode($0)) }
    bad = animated
    bad.layers[0].pathFollow?.progress.modifier = .noise(amplitude:1,seed:3)
    refuse(bad) { _ = try ProjectFile.decode(JSONEncoder().encode($0)) }
    print("PASS malformed source, time, missing key, cycle, nonfinite values and unsupported combinations refused atomically")
}
try guards()

func warp() throws {
    var p = baseProject()
    let c = Vec2(160,90)
    var guide = drawing("Orbit",[shape("#BBDDCC",Shapes.circle(center:c,r:60))])
    guide.visible = false
    let ribbon = drawing("Ribbon",[shape("#FFCC31",Shapes.rect(Rect(center:.zero,size:Vec2(120,10))))])
    p.layers=[ribbon,guide]
    try bind(ribbon,guide,in:&p,from:-1,to:1,bend:true)
    let pose = Pose(project:p,time:1)
    let bend = pose.pathBends[ribbon.id]!
    let warp = pose.layerTransform[ribbon.id]!
    for x in stride(from:-60.0,through:60.0,by:3) {
        let actual = warp.apply(bend.apply(Vec2(x,0)))
        near(actual,Vec2(160+60*sin(x/60),90-60*cos(x/60)),0.24)
    }
    near(anchor(p,ribbon,0),anchor(p,ribbon,1))
    let sample=VectorPointPose(layer:p.layers[0],pose:pose)!
    let tessellated = try sample.renderedArt(layer:p.layers[0],pose:pose)
    ck(tessellated.shapes[0].commands.count > 20,"interior of long straight edges bends")
    try writeProof(p,"Path-Bend")
    var image = Layer(name:"Mapped",kind:.image,pivot:.zero,bounds:Rect(center:.zero,size:Vec2(120,10)))
    let pixel=Asset(id: UUID(),name:"Saffron",pngBase64:"iVBORw0KGgoAAAANSUhEUgAAAHgAAAAKCAIAAADw7A1PAAAAMklEQVR4nO3QAQkAMAwEsUqfz3kpc9HBN3ACjlTfo4Hq+8GSQIPOCjTorECDzgo06KweSGwB1tC5/TUAAAAASUVORK5CYII=")
    image.assetID=pixel.id
    p.assets=[pixel]; p.layers=[image,guide]
    try bind(image,guide,in:&p,from:0,to:1,bend:true)
    let atZero=Pose(project:p,time:0)
    let grid=try CurverImageGrid(layer:p.layers[0],pose:atZero)
    let frame=atZero.layerTransform[image.id]!
    for (src,dst) in zip(grid.source,grid.vertices) {
        let radius=frame.apply(dst).distance(to:c)
        ck(abs(radius - (60-src.y)) < 0.4,"image UVs follow orbit without flat tails")
    }
    try writeProof(p, "Path-Image")
    let text = Layer(name: "Editable caption", kind: .text, pivot: .zero,
                     bounds: Rect(center: .zero, size: Vec2(116,24)),
                     text: TextSpec(text: "SILK & SEA", fontSize: 17, colorHex: "#FCEB70"))
    p.layers = [text, guide]; p.assets = []
    try bind(text, guide, in: &p, from: 0, to: 1, bend: true)
    let t = try StandaloneSVG.encode(p, time: 0.5)
    let still = String(decoding: t, as: UTF8.self)
    ck(still.contains("SILK &amp; SEA") && still.contains("cv0Mask"), "live editable text run, shared UV writer and escaping")
    try writeProof(p, "Path-Text")
    var wrapped = p
    wrapped.layers[0].text?.boxWidth = 64
    refuse(wrapped) { try ProjectFile.validate($0) }
    print("PASS closed-path laps, analytic bent ribbon probes and \(grid.vertices.count) image UV vertices")
}
try warp()
try writeProof(tide(), "Moon-Tide")
print("PASS \(checks) total Follow Path assertions")
