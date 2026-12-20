import Foundation

let work = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let fm = FileManager.default

func check(_ condition: @autoclosure () -> Bool, _ message: String = "check failed", line: Int = #line) {
    if !condition() { fatalError("\(message), line \(line)") }
}
func near(_ a: Double, _ b: Double, line: Int = #line) { check(abs(a - b) < 1e-5, "\(a) != \(b)", line: line) }
func rejected(_ fn: () throws -> Void, line: Int = #line) {
    do { try fn(); fatalError("unexpected success at \(line)") } catch {}
}
func firstAnchor(_ s: VectorShape) -> Vec2 {
    guard case .move(let pos) = s.commands.first else { fatalError("missing anchor") }
    return pos
}
func saveHTML(_ p: Project, _ name: String) throws {
    let html = HTMExport.encode(project: p, audio: nil, options: .init(fps: p.fps))
    check(!html.isEmpty)
    try Data(html.utf8).write(to: work.appendingPathComponent(name + ".html"))
}

func track(_ values: [(Int, Double)]) -> Track {
    Track(keys: values.map { Keyframe(time: Double($0.0) / 24, value: $0.1, easing: .linear) })
}

func paperFlight() throws -> Project {
    // Original vector scene made only for this exchange test.
    var p = Project(name: "纸翼 · Paper Flight")
    p.fps = 24; p.duration = 4; p.canvasWidth = 960; p.canvasHeight = 540
    p.transparentBackground = false; p.backgroundHex = "#B0DAD3"
    let center = Vec2(480, 270)
    func poly(_ color: String, _ points: [(Double, Double)]) -> VectorShape {
        VectorShape(fillHex: color, commands: Shapes.polygon(points.map { Vec2($0.0, $0.1) }))
    }
    func disc(_ color: String, _ x: Double, _ y: Double, _ r: Double) -> VectorShape {
        VectorShape(fillHex: color, commands: Shapes.circle(center: Vec2(x, y), r: r))
    }
    func vector(_ name: String, _ shapes: [VectorShape], order: Int, parent: UUID? = nil, pivot: Vec2? = nil) -> Layer {
        let art = VectorArt(shapes: shapes)
        return Layer(name: name, kind: .vector, parentID: parent, order: order, art: art, pivot: pivot ?? center, bounds: art.bounds)
    }
    let sky = vector("落日", [
        disc("#D1E3CC", 712, 211, 155), disc("#F5E7C1", 712, 211, 126), disc("#FFF0CB", 712, 211, 101),
        poly("#D6E7D7", [(0, 225), (169, 223), (210, 228), (389, 233), (0, 233)]),
        poly("#FCEDD1", [(500, 148), (590, 147), (647, 152), (516, 152)]),
        poly("#F9EDCE", [(762, 175), (898, 181), (960, 181), (960, 187), (812, 185)])
    ], order: 0)
    let hills = vector("远山", [
        poly("#93BEB3", [(0, 249), (107, 194), (206, 248), (300, 236), (420, 292), (544, 185), (648, 251), (760, 261), (883, 206), (960, 241), (960, 540), (0, 540)]),
        poly("#669E99", [(0, 230), (151, 275), (238, 303), (377, 255), (530, 322), (666, 286), (773, 314), (900, 238), (960, 204), (960, 540), (0, 540)]),
        poly("#477D80", [(0, 289), (98, 301), (300, 350), (507, 323), (601, 349), (706, 344), (960, 256), (960, 540), (0, 540)]),
        poly("#85C2B7", [(0, 352), (960, 352), (960, 540), (0, 540)]),
        poly("#F9EAC6", [(608, 356), (798, 356), (641, 362), (777, 366), (631, 373), (726, 379), (633, 382), (747, 393), (565, 397), (671, 392), (599, 381), (703, 374), (624, 362)])
    ], order: 1)
    var front = [
        poly("#26575E", [(0, 300), (147, 368), (309, 434), (512, 479), (738, 446), (960, 321), (960, 540), (0, 540)]),
        poly("#173F4A", [(0, 362), (173, 419), (288, 462), (508, 499), (777, 453), (960, 410), (960, 540), (0, 540)])
    ]
    for i in 0..<27 {
        let x = Double(i) * 38
        let y = 501 - pow(abs(x - 480) / 480, 1.8) * 115
        let h = Double(24 + (i * 29) % 62) * (0.6 + abs(x - 480) / 430)
        let a = h * 0.19
        front.append(poly("#173F4A", [(x,y-h),(x+a*0.75,y-h*0.36),(x+a*0.36,y-h*0.46),
                                      (x+a,y),(x-a,y),(x-a*0.4,y-h*0.43),(x-a*0.7,y-h*0.34)]))
    }
    let trees = vector("松林", front, order: 5)
    var group = Layer(name: "迎风", kind: .group, order: 2, pivot: Vec2(230, 176))
    group.anim.x = track([(0, 0), (48, 270), (95, 538)])
    group.anim.y = track([(0, 0), (24, -37), (48, 4), (72, -45), (95, -12)])
    group.anim.rotation = track([(0, -6), (24, 4), (48, -8), (72, 2), (95, 5)])
    let body = vector("纸翼 · 机身", [
        poly("#872E3A", [(145,170), (305,144), (202,210)]),
        poly("#FF583E", [(152,219), (305,144), (209,193)]),
        poly("#FFB08A", [(201,188), (305,144), (203,209)])
    ], order: 3, parent: group.id)
    func top(_ height: Double) -> VectorArt {
        VectorArt(shapes: [
            poly("#DB3F32", [(130, height), (305,144), (202,189)]),
            poly("#FFF0CF", [(130,height), (305,144), (161,height+13)])
        ])
    }
    var wing = vector("纸翼 · 折痕", top(130).shapes, order: 4, parent: group.id)
    for (n, y) in [(0,130.0),(24,151.0),(48,118.0),(72,145.0),(95,128.0)] {
        try wing.keyVectorArt(top(y), at: Double(n) / 24, easing: .linear)
    }
    group.childIDs = [body.id, wing.id]
    p.layers = [sky, hills, group, body, wing, trees]
    p.markers = [.init(time: 0, name: "启程"), .init(time: 2, name: "风口"), .init(time: 3, name: "入云")]
    let flags = Dictionary(uniqueKeysWithValues: p.layers.map { ($0.id, $0.id != group.id) })
    p.layerComps = [.init(id: UUID(), name: "空镜", visibility: flags)]
    try ProjectFile.validate(p)
    return p
}

func sample() throws {
    let source = try paperFlight()
    let output = try MohoExchange.encode(source)
    let target = work.appendingPathComponent("PaperFlight.moho")
    try output.bytes.write(to: target)
    let d = try MohoExchange.load(target)
    let copy = d.project
    check(d.version == 1040 && copy.layers.count == 6 && d.shapeCount == 45 && d.pointKeys == 5)
    check(copy.markersList.map(\.name) == ["启程", "风口", "入云"])
    check(copy.layerCompList.first?.visibility == source.layerCompList.first?.visibility)
    check(copy.layers[2].childIDs == source.layers[2].childIDs)
    for frame in [0, 1, 23, 24, 48, 72, 95] {
        let t = Double(frame) / 24
        let a = Pose(project: source, time: t), b = Pose(project: copy, time: t)
        for i in [3, 4] {
            let l = source.layers[i], r = copy.layers[i]
            let before = a.layerTransform[l.id]!.apply(firstAnchor(l.vectorArt(at: t)!.shapes[0]))
            let after = b.layerTransform[r.id]!.apply(firstAnchor(r.vectorArt(at: t)!.shapes[0]))
            near(before.x, after.x); near(before.y, after.y)
        }
    }
    let pack = work.appendingPathComponent("PaperFlight.animuse-pack")
    try ProjectPack.save(copy, audioURL: nil, to: pack)
    let reopened = try ProjectPack.load(Data(contentsOf: pack)).0
    check(copy == reopened)
    try saveHTML(reopened, "PaperFlight")
    print("PASS created .moho → editable 6 layers / 45 shapes / 5 point keys / 3 markers / 1 comp → native .animuse-pack → HTML")
}

func rigCheck() throws {
    var p = try paperFlight()
    var root = Bone(name: "A", head: Vec2(100,120), length: 35, restAngle: -10)
    root.anim.rotation = track([(0, 22), (24, 80), (95, 4)])
    var child = Bone(name: "B", parentID: root.id, head: Vec2(35,0), length: 65, restAngle: 73)
    child.anim.rotation = track([(0, -8), (48, -20)])
    p.bones = [root, child]
    p.layers[3].boundBoneIDs = [child.id]; p.layers[3].bindingMode = .rigid
    p.camera.useTrackCenter = true
    p.camera.x = track([(0, 475), (95, 495)])
    p.camera.y = track([(0, 280), (95, 290)])
    p.camera.zoom = track([(0, 1.2), (95, 1.65)])
    let out = try MohoExchange.encode(p)
    let d = out.preview.project
    check(d.bones.count == 2 && d.bones[1].parentID == d.bones[0].id)
    check(d.layer(p.layers[3].id)?.boundBoneIDs == [d.bones[1].id])
    for t in [0.0, 0.5, 1, 2, 95 / 24.0] {
        let a = Pose(project: p, time: t), b = Pose(project: d, time: t)
        near(a.boneTail(child).distance(to: b.boneTail(d.bones[1])), 0)
        near(a.camera.center.distance(to: b.camera.center), 0)
        near(a.camera.zoom, b.camera.zoom)
    }
    p.bones[1].fkFollow = FKFollowSpec(source: root.id, frames: 2, mix: 0.6)
    p.layers[3].rigidBindOffset = AffineTransform.translation(Vec2(5, -2))
    let loss = try MohoExchange.encode(p).preview
    check(loss.notes.contains { $0.contains("FK 跟随与延迟") && $0.contains("刚性绑定姿态偏移") })
    check(loss.project.bones[1].fkFollow == nil && loss.project.layer(p.layers[3].id)?.rigidBindOffset == nil)
    print("PASS rigid binding, FK tips, animated camera, frame-zero vs first visible key and FK/offset loss notices")
}

func boundaryTests() throws {
    let good = try Data(contentsOf: work.appendingPathComponent("fixture.moho"))
    let sliced = (Data([0,0,0]) + good).dropFirst(3)
    let d = try MohoExchange.decode(sliced, name: "fixture")
    check(d.project.name == "fixture")
    check(d.shapeCount == 1 && d.version == 1045)
    let layer = d.project.layers[0]
    near(d.project.duration, 1); near(layer.pivot.x, 200); near(layer.pivot.y, 100)
    near(layer.anim.x.value(at: 0), 50); near(layer.anim.y.value(at: 0), -25)
    near(layer.anim.x.value(at: 11/24.0), 75)
    near(layer.anim.opacity.value(at: 0), 0.5)
    check(layer.art!.shapes.first?.fillHex == "#BC0066")
    near(layer.art!.shapes[0].strokeWidth, 2)
    let r = try MohoExchange.load(work.appendingPathComponent("fixture.mohoproj"))
    check(r.shapeCount == 1)
    let clean = try MohoExchange.encode(d.project)
    check(clean.bytes.range(of: Data("SECRET_SHOULD_NOT_ROUNDTRIP".utf8)) == nil)
    let bad = try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("bad-") }
    check(bad.count >= 32)
    let roll = try MohoExchange.load(work.appendingPathComponent("preroll.mohoproj"))
    let group = roll.project.layers[0]
    check(group.anim.switchIndex.value(at: 0) == 1 && group.anim.switchIndex.value(at: 6/24.0) == 0)
    check(roll.notes.contains { $0.contains("外部切换表") })
    let cleanRoll = try MohoExchange.encode(roll.project)
    check(cleanRoll.bytes.range(of: Data("SECRET_SHOULD_NOT_ROUNDTRIP".utf8)) == nil)
    for url in bad { rejected { _ = try MohoExchange.load(url) } }
    rejected { _ = try MohoExchange.encode(Project()) }
    var p = try paperFlight()
    for seconds in [119,120,121,600] {
        p.duration = Double(seconds)
        let written = try MohoExchange.encode(p)
        let reopened = try MohoExchange.decode(written.bytes,name:"long").project
        near(reopened.duration,p.duration)
        check(!MohoPreflight.inspect(reopened).findings.contains { $0.code == "documentLimits" })
    }
    for rate in [24000,30000,60000] {
        try p.setFrameRate(numerator:rate,denominator:1001)
        p.duration = 600
        let frames = Int(ceil(600 * Double(rate) / 1001))
        let first = try MohoExchange.encode(p).preview.project
        near(first.duration,p.frameClock.seconds(frames))
        let second = try MohoExchange.encode(first).preview.project
        near(second.duration,first.duration)
        p.duration = p.frameClock.seconds(frames+1)
        check(MohoPreflight.inspect(p).findings.contains { $0.code == "documentLimits" })
        rejected { _ = try MohoExchange.encode(p) }
    }
    print("PASS W06 sparse long-document exchange, 119/120/121/600 s and 3 fractional boundaries")
    print("PASS deflated ZIP + raw JSON + nonzero Data slice + ignored scripts/links + \(bad.count+2) rejection paths")
}

func supplied(_ root: URL) throws {
    let cases = [
        ("ball.moho", 1040, 1, 0, 2, 25), ("rocket.moho", 1040, 5, 0, 10, 9),
        ("skeleton.moho", 1040, 8, 35, 44, 0), ("hand puppet.moho", 1040, 5, 5, 8, 8),
        ("virus.moho", 1040, 12, 23, 17, 0), ("Check-Line.mohoproj", 1045, 1, 0, 3, 0),
        ("SlickObjectTransition.mohoproj", 1038, 7, 0, 6, 6)
    ]
    for (name, version, layers, bones, shapes, keys) in cases {
        let draft = try MohoExchange.load(root.appendingPathComponent(name))
        let p = draft.project
        check(draft.version == version && p.layers.count == layers && p.bones.count == bones, name)
        check(draft.shapeCount == shapes && draft.pointKeys == keys, name)
        let native = try ProjectFile.decode(JSONEncoder().encode(p))
        check(native == p)
        let written = try MohoExchange.encode(native)
        try written.bytes.write(to:work.appendingPathComponent("Style-"+name+".moho"))
        let round = written.preview
        check(round.shapeCount == shapes && round.project.bones.count == bones)
        if name == "ball.moho" {
            check(p.fps == 24 && p.duration == 10)
            let layer = p.layers[0]
            let a = layer.vectorArt(at: 0)!.shapes[1], b = layer.vectorArt(at: 29/24.0)!.shapes[1]
            check(a.fillHex == "#CF103D")
            near(firstAnchor(a).x, 640 - 1.199205 * 360)
            near(firstAnchor(a).y, 360 - 0.815573 * 360)
            near(firstAnchor(b).y, 360 + 0.383632 * 360)
        }
        print("PASS \(name) v\(version) · \(layers) layers / \(bones) bones / \(shapes) shapes / \(keys) point frames; Animuse readback only")
    }
}

/// This checks only the actual *local* exchange payload and its warning,
/// not desktop Moho's ability to import it or preserve unsupported settings.
func nativeLossWarning() throws {
    var p = try paperFlight()
    let baseline = try MohoExchange.encode(p)
    check(!baseline.preview.notes.contains(where: { $0.contains("可编辑设置") }))
    var referenced = p
    let original = referenced.layers[0].id
    let instance = try referenced.makeLayerReference(to:original)
    let i = referenced.layerIndex(instance)!
    referenced.layers[i].anim.x = track([(0,35),(24,68)])
    referenced.layers[0].anim.y = track([(0,2),(24,20)])
    let exported = try MohoExchange.encode(referenced)
    check(exported.preview.notes.contains { $0.contains("实时图层引用") })
    check(exported.preview.project.localLayerReferences.isEmpty)
    check(exported.preview.project.layers.count == p.layers.count + 1)
    guard let replica = exported.preview.project.layer(instance) else { fatalError("missing independent reference") }
    near(replica.anim.x.value(at:1),68)
    near(replica.anim.y.value(at:1),20)
    check(referenced.localLayerReferences[instance]?.source == original)
    print("PASS local reference exported as an independent Moho layer with loss notice and both axes intact")
    var risk = p
    var order = Track(defaultValue:0, isDiscrete:true)
    try order.putArtKey(time:0.5,value:2,ease:.linear)
    risk.layers[0].art?.shapes[0].paintOrderTrack = order
    try risk.layers[0].setLiquidShape(at:1,operation:.blend,rounding:4)
    try risk.layers[0].keyLiquidRadius(at:1,radius:18,time:1)
    check(MohoPreflight.summary(risk).contains("形状排序动画"))
    let native = try MohoExchange.encode(risk)
    check(native.preview.notes.contains { $0.contains("形状排序动画") && $0.contains("液态半径动画") })
    check(risk.layers[0].art?.hasRadiusKeys == true && risk.layers[0].art?.hasStackKeys == true)
    print("PASS native painter order and radius loss warning; source tracks preserved")
    try FilmExposure().apply(to:&p)
    let single = try MohoExchange.encode(p)
    let singleNote = single.preview.notes.first { $0.contains("可编辑设置") }
    check(singleNote?.contains("快门与胶片颗粒") == true)
    check(singleNote?.contains("立体相机") == false)
    try StereoEdit.set(baselineMM: 64, convergenceM: 10, layout: .pair, swapEyes:false).apply(to:&p)
    let pin = try LocalRigTools.apply(.pin(layer:p.layers[3].id,name:"Pin",center:Vec2(145,170),radius:72),in:&p)
    try JointPatch.apply(.create(name:"Seam",source:p.layers[3].id,bone:pin[0],offset:.zero,radius:10,color:"#872E3A"),in:&p)
    try JointPatch.apply(.create(name:"Live seam",source:p.layers[3].id,bone:pin[0],offset:.zero,radius:12,color:"",liveFill:true),in:&p)
    let key = CurverKey(time:0, controls:[Vec2(0,0),Vec2(300,174)], widths:[1,1], easing:.linear, hold:false)
    p.layers[0].curvers = [CurverTrack(start:.zero,end:Vec2(300,8),compress:false,radius:0,bones:[],keys:[key])]
    p.audio = AudioTrack(fileName:"test.m4a",displayName:"Cue",duration:4)
    let digest = String(repeating:"a3",count:32)
    p.audio?.externalMedia = MediaIdentity(sha256:digest,bytes:1)
    let out = try MohoExchange.encode(p)
    let alerts = out.preview.notes.filter { $0.contains("可编辑设置") }
    check(alerts.count == 1)
    for name in ["曲线变形","关节补片","局部针骨","立体相机","外部媒体","快门与胶片颗粒"] {
        check(alerts[0].contains(name),name)
    }
    let d = try MohoExchange.decode(out.bytes,name:"Loss")
    check(d.project.camera.exposure == nil && d.project.camera.multiplane?.stereo == nil)
    check(!d.project.layers.contains { $0.hasCurvers || $0.jointPatch != nil || $0.externalMedia != nil })
    check(!d.project.bones.contains { $0.tags.contains("local-rig:pin") })
    check(out.preview.notes.contains { $0.contains("同名空图层") })
    for name in ["Seam","Live seam"] {
        check(d.project.layers.first(where: { $0.name == name })?.art?.isEmpty != false)
        check(p.layers.first(where: { $0.name == name })?.art?.isEmpty == false)
    }
    check(d.project.audio == nil && out.bytes.range(of:Data(digest.utf8)) == nil)
    print("PASS six unsupported settings disclosed; local .moho readback excludes them; not desktop acceptance")
}

func newCopyVisibilityChecks() throws {
    for (rate,denominator) in [(24,1),(24_000,1001),(30_000,1001)] {
        // Static geometry isolates the visibility clock from unrelated
        // point/transform resampling at the three different frame rates.
        var p = Project(name:"Held exposure exchange")
        p.canvasWidth = 640; p.canvasHeight = 360
        try p.setFrameRate(numerator:rate,denominator:denominator)
        let clock = p.frameClock
        p.duration = clock.seconds(96)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#C34F31",
            commands:Shapes.rect(Rect(minX:100,minY:80,maxX:200,maxY:160)))])
        let plate = Layer(name:"Plate",kind:.vector,order:0,art:art,bounds:art.bounds)
        let backdrop = Layer(name:"Backdrop",kind:.vector,order:1,art:art,bounds:art.bounds)
        var container = Layer(name:"Exposure group",kind:.group,order:2)
        let drawing = Layer(name:"Actor",kind:.vector,parentID:container.id,order:3,art:art,bounds:art.bounds)
        let alternate = Layer(name:"Hidden actor",kind:.vector,parentID:container.id,order:4,art:art,bounds:art.bounds)
        container.childIDs = [drawing.id,alternate.id]
        p.layers = [plate,backdrop,container,drawing,alternate]
        let group = container.id, leaf = drawing.id, hidden = alternate.id
        p.layers[2].timelineBlock = TimelineBlock(start:clock.seconds(8),gates:[
            .init(time:clock.seconds(4),shown:false),
            .init(time:clock.seconds(12),shown:true),
            .init(time:clock.seconds(24),shown:false),
            .init(time:clock.seconds(36),shown:true)
        ])
        p.layers[3].timelineBlock = TimelineBlock(gates:[
            .init(time:0,shown:false),.init(time:clock.seconds(16),shown:true),
            .init(time:clock.seconds(48),shown:false),.init(time:clock.seconds(60),shown:true)
        ])
        p.layers[3].anim.opacity = Track(keys:[
            Keyframe(time:0,value:0.25,easing:.linear),
            Keyframe(time:clock.seconds(95),value:0.75,easing:.linear)
        ])
        p.layers[4].visible = false
        p.layers[4].timelineBlock = TimelineBlock(gates:[.init(time:clock.seconds(30),shown:false)])
        let saved = p
        let output = try MohoExchange.encode(p)
        let q = try MohoExchange.decode(output.bytes,name:"Visibility")
        let raw = try MohoExchange.prepared(output.bytes).1
        let top = raw["layers"] as? [MohoExchange.Object] ?? []
        let children = top.first(where:{ $0["uuid"] as? String == group.uuidString.lowercased() })?["layers"] as? [MohoExchange.Object] ?? []
        let row = children.first(where:{ $0["uuid"] as? String == leaf.uuidString.lowercased() })
        let fx = row?["layer_effects"] as? MohoExchange.Object
        let tape = MohoReader.VisibilityTape(fx?["visibility"])
        check(tape?.frames == [0,17,49,61] && tape?.values == [false,true,false,true],
              "New copy has sparse independent native Bool exposure keys")
        check(row?["animated_layer_effects"] as? Bool == true)
        check(output.preview.receipt?.counts["visibilityLayers"] == 3 &&
              output.preview.receipt?.findings.contains(where:{ $0.code == "visibility" }) == false)
        for id in [group,leaf,hidden] {
            guard let before = p.layer(id),let after = q.project.layer(id) else { fatalError("missing visibility layer") }
            check(before.visible == after.visible)
            for frame in 0..<96 {
                for fraction in [0.0,0.25,0.5,0.75] {
                    let time = clock.seconds(frame)+fraction/clock.rate
                    check((before.timelineBlock?.shown(at:time) ?? true) == (after.timelineBlock?.shown(at:time) ?? true),
                          "New copy retains exposure at whole and subframes")
                    near(before.anim.opacity.value(at:time),after.anim.opacity.value(at:time))
                }
            }
        }
        check(saved == p,"Clean copy never mutates the native document")
        let reopened = try ProjectFile.decode(JSONEncoder().encode(q.project))
        check(reopened == q.project,"Imported native visibility tracks survive document reopening")
        var unsupported = p
        unsupported.layers[3].timelineBlock = TimelineBlock(gates:[.init(time:clock.seconds(2)+0.5/clock.rate,shown:false)])
        let preflight = MohoPreflight.inspect(unsupported)
        check(preflight.counts["visibilityLayers"] == 2 &&
              preflight.findings.contains(where:{ $0.code == "visibility" && $0.level == .omitted && $0.count == 1 }))
        var empty = unsupported
        empty.layers[4].art = VectorArt(shapes:[])
        let emptyReview = MohoPreflight.inspect(empty)
        check(emptyReview.counts["visibilityLayers"] == 1 &&
              emptyReview.findings.contains(where:{ $0.code == "visibility" && $0.count == 2 }),
              "An omitted empty vector cannot be counted as exported visibility")
        let downgraded = try MohoExchange.encode(unsupported)
        check(downgraded.preview.notes.contains(where:{ $0.contains("非整帧") }) &&
              downgraded.preview.project.layer(leaf)?.timelineBlock == nil,
              "Unsupported subframe gate is explicitly disclosed, never rounded")
    }
    print("PASS clean-copy visibility: three frame clocks, sparse Bool keys, saved eye, independent alpha and unsupported gate warning; local readback only")
}

func composedMatteRefusal() throws {
    let original = try MohoExchange.encode(paperFlight()).bytes
    let url = work.appendingPathComponent("ComposedMatteSource.moho")
    try original.write(to:url)
    let p = try MohoExchange.load(url).project
    guard let group = p.layers.first(where:{ $0.kind == .group }),
          let target = p.layers.first(where:{ $0.isRenderable && $0.parentID == nil }) else {
        fatalError("missing Moho baseline fixture")
    }
    let retained = try MohoOverlay.preview(p,original:url).output.bytes
    check(!retained.isEmpty)
    var direct = p
    try GroupCompositeEdit.apply(target:group.id,isolate:true,blend:.normal,opacity:nil,at:0,in:&direct)
    try MaskStackEdit.apply(.set(target:target.id,entries:[.init(source:group.id,composited:true)]),in:&direct)
    var membership = p
    try GroupCompositeEdit.apply(target:group.id,isolate:true,blend:.normal,opacity:nil,at:0,in:&membership)
    let host = try GroupCompositeEdit.create(name:"合成来源父组",members:[target.id,group.id],in:&membership)
    try GroupCompositeEdit.routeMask(target:host,policy:.init(seed:.hide,rules:[
        .init(child:group.id,role:.compositeAddHidden)
    ]),in:&membership)
    for draft in [direct,membership] {
        for overlay in [false,true] {
            do {
                if overlay { _ = try MohoOverlay.preview(draft,original:url) }
                else { _ = try MohoExchange.encode(draft) }
                check(false,"unsupported composited matte silently disappeared from Moho export")
            } catch MohoExchange.Problem.compositeMatte {
                check(true,"strict composited matte refusal")
            }
        }
    }
    let untouched = try Data(contentsOf:url)
    check(untouched == original,"writeback refusal leaves original bytes intact")
    print("PASS both composited matte modes explicitly refused by both Moho deliverers; original unchanged")
}

try composedMatteRefusal()
try actionChecks()
try longOrdinaryActionChecks()
try nativeLossWarning()
try newCopyVisibilityChecks()
try boundaryTests()
try sample()
try rigCheck()
if let path = ProcessInfo.processInfo.environment["MOHO_FIXTURES"] { try supplied(URL(fileURLWithPath: path)) }

try switchChecks()
if let path = ProcessInfo.processInfo.environment["MOHO_SWITCH_FIXTURES"] { try switchFixtures(URL(fileURLWithPath:path)) }
try railChecks()

try overlayChecks()
try physicsExchangeChecks()
try pointRigChecks()
try sharedLineWidthLegacyChecks()
if let path = ProcessInfo.processInfo.environment["MOHO_COURSE_FIXTURES"] {
    try officialCourseChecks(URL(fileURLWithPath:path))
    try pointRigCourseChecks(URL(fileURLWithPath:path))
    try sharedCourseWidthChecks(URL(fileURLWithPath:path))
}
if let path = ProcessInfo.processInfo.environment["MOHO_FIXTURES"] {
    try overlayPublic(URL(fileURLWithPath:path),names:["ball.moho","rocket.moho","skeleton.moho","hand puppet.moho","virus.moho","Check-Line.mohoproj","SlickObjectTransition.mohoproj"])
}
if let path = ProcessInfo.processInfo.environment["MOHO_SWITCH_FIXTURES"] {
    try overlayPublic(URL(fileURLWithPath:path),names:["ayman.moho","ep01_scene1_redwater.moho","ep02_sc01_open_loop_hook.moho"])
}

if let path = ProcessInfo.processInfo.environment["MOHO_SWITCH_RENAME_FIXTURES"] {
    try sourceSwitchDrawingRenameChecks(URL(fileURLWithPath:path))
}
