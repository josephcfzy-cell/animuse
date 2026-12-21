// The original D15 counterexample: the dividing line of a circle moves 9 px.
// No project point may belong to the live fill; verify native sampled paths,
// actual editor transactions, archived animation, browser and SVG exports.
func linkedBucketTests28() throws {
    let before = checks
    let amber = "#FBAA32", blue = "#1769CD", ink = "#41628A"
    func outline(_ commands:[PathCommand]) -> VectorShape {
        VectorShape(fillHex:"#00000000",strokeHex:ink,strokeWidth:4,commands:commands)
    }
    let rim = outline(Shapes.circle(center:Vec2(60,70),r:42))
    let divider = outline([.move(Vec2(70,5)),.line(Vec2(70,150))])
    func scene(_ shapes:[VectorShape]) -> Project {
        let a = VectorArt(shapes:shapes)
        let l = Layer(name:"线稿",kind:.vector,art:a,pivot:a.bounds.center,bounds:a.bounds)
        var project = Project(name:"联动填色 · 穿过圆的直线")
        project.canvasWidth = 240; project.canvasHeight = 160; project.duration = 2; project.fps = 24
        project.transparentBackground = true
        project.layers = [l]
        return project
    }
    let source = scene([rim,divider]), id = source.layers[0].id
    let editor = AppModel(); editor.project = source
    func apply(_ x:Double,_ color:String,_ mode:VectorBucket.Mode = .linked) throws {
        _ = try editor.fillVectorRegion(layerID:id,seed:Vec2(x,70),gap:0,color:color,mode:mode)
    }
    func display(_ q:Project,_ t:Double = 0) throws -> VectorArt {
        guard let a = RenderInputs.pointFrame(layer:q.layers[0],pose:Pose(project:q,time:t))?.art else { throw VectorBucket.Problem.linked }
        return a
    }
    func moved(_ q:Project,_ dx:Double,at time:Double? = nil) throws -> Project {
        var next = q
        guard let slot = next.layers[0].art?.shapes.firstIndex(where:{$0.bucketRole == .divider}) else { throw VectorBucket.Problem.linked }
        try PointGroupEdit.apply(layerID:id,shape:slot,anchors:[],operation:.affine(scale:Vec2(1,1),rotation:0,
            shear:.zero,offset:Vec2(dx,0)),time:time ?? 0,keyed:time != nil,in:&next)
        return next
    }
    func inspect(_ q:Project) throws -> Project {
        let packet = out.appendingPathComponent("Linked-Fill.animuse-pack")
        try ProjectPack.save(q,audioURL:nil,to:packet)
        let result = try ProjectPack.load(Data(contentsOf:packet)).0
        check(result == q,"live paint and source-only animation round-trip")
        return result
    }
    func writeHTML(_ q:Project,_ name:String) throws {
        let body = HTMExport.encode(project:q,audio:nil,options:.init(fps:24))
        check(!body.isEmpty,"linked subject HTML")
        try body.write(to:out.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
    }
    try apply(40,amber)
    let linked = editor.project, art = linked.layers[0].art!
    check(art.shapes[0].commands.isEmpty && art.shapes[0].bucketRole == .positive)
    check(PointEditing.points(in:art).count == PointEditing.points(in:source.layers[0].art!).count)
    check(art.shapes.dropFirst().map(\.commands) == [rim.commands,divider.commands])
    check(editor.history.undoStack.count == 1 && editor.history.undo(current:linked,time:0)?.0 == source)
    struct LegacyArt: Decodable { let shapes:[VectorShape]; let bounds:Rect }
    let tagged = try JSONEncoder().encode(art)
    reject { _ = try JSONDecoder().decode(LegacyArt.self,from:tagged) }
    let old = try JSONEncoder().encode(source.layers[0].art!)
    check(try JSONDecoder().decode(LegacyArt.self,from:old).shapes.count == 2)
    var ambiguous = try JSONSerialization.jsonObject(with:tagged) as! [String:Any]
    ambiguous["shapes"] = [Any]()
    reject { _ = try JSONDecoder().decode(VectorArt.self,from:JSONSerialization.data(withJSONObject:ambiguous)) }
    ambiguous.removeValue(forKey:"linkedShapesV1")
    ambiguous["shapes"] = (try JSONSerialization.jsonObject(with:tagged) as! [String:Any])["linkedShapesV1"]
    reject { _ = try JSONDecoder().decode(VectorArt.self,from:JSONSerialization.data(withJSONObject:ambiguous)) }
    let original = try display(linked)
    check(original.shapes[0].commands.contains { if case .cubic = $0 {return true};return false })
    let shifted = try moved(linked,9)
    let after = try display(shifted)
    check(original.shapes[0].commands != after.shapes[0].commands,"moving the source must move the boundary")
    check(try VectorBucket.sample(layerID:id,seed:Vec2(74,70),time:0,in:shifted).color == amber)
    reject { _ = try VectorBucket.sample(layerID:id,seed:Vec2(74,70),time:0,in:linked) }
    try writeHTML(linked,"Linked-Before")
    try writeHTML(shifted,"Linked-After")
    // A non-intersecting divider hides the side rather than leaking colour.
    let open = try moved(linked,50)
    check(try display(open).shapes[0].commands.isEmpty)
    check(try display(moved(open,-50)) == original)
    // Recompute sides: after crossing the original seed, the selected half
    // stays on its directed side. Cross a curve endpoint exactly as well.
    check(try VectorBucket.sample(layerID:id,seed:Vec2(24,70),time:0,in:moved(linked,-36)).color == amber)
    check(try VectorBucket.sample(layerID:id,seed:Vec2(42,70),time:0,in:moved(linked,-10)).color == amber)
    editor.project = linked
    try apply(89,blue)
    let pair = editor.project
    check(pair.layers[0].art?.shapes.count == 4)
    reject { try apply(89,amber) }
    check(editor.project == pair)
    try apply(89,"#0A9966",.recolor)
    check(try VectorBucket.sample(layerID:id,seed:Vec2(89,70),time:0,in:editor.project).color == "#0A9966")
    try apply(89,"",.bake)
    check(editor.project.layers[0].art?.shapes[0].bucketRole == nil && editor.project.layers[0].art?.hasBucketRegions == true)
    try apply(40,"",.bake)
    check(editor.project.layers[0].art?.hasBucketRegions == false)
    check(try display(editor.project).shapes[1] == original.shapes[0])
    let savedBake = try JSONEncoder().encode(editor.project.layers[0].art!)
    check(try JSONDecoder().decode(LegacyArt.self,from:savedBake).shapes.count == 4)
    let movie = try inspect(moved(pair,9,at:1))
    try writeHTML(movie,"Linked-Fill")
    let fixture = movie.layers[0]
    for f in 0...24 {
        let time = movie.frameClock.seconds(f)
        let art = try display(movie,time)
        let x = art.shapes[3].commands[0].endPoint!.x
        for k in 0...1 {
            let endpoints = art.shapes[k].commands.compactMap(\.endPoint)
            check(endpoints.count >= 2 && abs(endpoints[0].x-x)<1e-6 && abs(endpoints.last!.x-x)<1e-6)
            check(abs(endpoints[0].distance(to:Vec2(60,70))-42)<0.014,"circular Bezier intersection")
        }
        let svg = try StandaloneSVG.encode(movie,time:time)
        check(String(decoding:svg,as:UTF8.self).contains(blue) && String(decoding:svg,as:UTF8.self).contains(amber))
        try svg.write(to:out.appendingPathComponent("Linked-\(f).svg"))
    }
    editor.project = movie
    reject { try apply(40,"",.bake) }
    check(editor.project == movie && fixture.pointAnimation?.keys.count == 2)
    // Existing point animation keeps key IDs/positions. The empty paint
    // slot adds no key coordinates and layout follows reordered shapes.
    var keyed = source
    try keyed.layers[0].keyPoint(PointRef(shape:1,command:0,role:.anchor),to:Vec2(76,5),at:1)
    let oldKeys = keyed.layers[0].pointAnimation?.keys
    editor.project = keyed; try apply(40,amber)
    check(editor.project.layers[0].pointAnimation?.keys == oldKeys)
    let decoded = try ProjectFile.decode(JSONEncoder().encode(editor.project))
    check(decoded == editor.project)
    var reordered = linked
    _ = try ShapeStackEdit.apply(layerID:id,selection:[1],move:.front,in:&reordered)
    check(try display(moved(reordered,9)).shapes[0] == after.shapes[0])
    var invalid = linked
    invalid.layers[0].art!.shapes[2].bucketRole = .rim
    reject { try ProjectFile.validate(invalid) }
    invalid = linked
    invalid.layers[0].art!.shapes[0].commands = [.move(.zero)]
    reject { try ProjectFile.validate(invalid) }
    for slot in 0..<3 {
        invalid = linked
        invalid.layers[0].art!.shapes[slot].bucketRole = nil
        reject { try ProjectFile.validate(invalid) }
        // Even replacing the deleted source at the same array index with
        // identical geometry may not redirect the link.
        reject { _ = try JSONEncoder().encode(invalid) }
    }
    invalid = pair
    invalid.layers[0].art!.shapes[0].bucketRole = .positive
    reject { try ProjectFile.validate(invalid) }
    for wrong in [[rim,outline([.move(Vec2(70,45)),.line(Vec2(70,85))])],
                  [rim,outline([.move(Vec2(102,0)),.line(Vec2(102,140))])],
                  [rim,divider,divider],
                  [rim,outline([.move(Vec2(70,0)),.quad(control:Vec2(40,20),to:Vec2(70,140))])]] {
        var value = scene(wrong)
        let stable = value
        reject { try VectorBucket.apply(layerID:stable.layers[0].id,seed:Vec2(40,70),gap:0,color:amber,mode:.linked,in:&value) }
        check(value == stable,"no static fallback for invalid live region")
    }
    for region in [Shapes.rect(Rect(minX:18,minY:28,maxX:102,maxY:112)),
                   [.move(Vec2(16,70)),.quad(control:Vec2(60,-10),to:Vec2(104,70)),.quad(control:Vec2(60,150),to:Vec2(16,70)),.close]] {
        var q = scene([divider,outline(region)])
        let uid = q.layers[0].id
        try VectorBucket.apply(layerID:uid,seed:Vec2(40,70),gap:0,color:amber,mode:.linked,in:&q)
        check(try VectorBucket.sample(layerID:uid,seed:Vec2(40,70),time:0,in:q).color == amber)
    }
    // Nonconvex straight-sided L outline and an animated multi-segment
    // divider. A folded divider must disappear and recover, never leak.
    let concave = outline([.move(Vec2(20,20)),.line(Vec2(110,20)),.line(Vec2(110,55)),
                           .line(Vec2(65,55)),.line(Vec2(65,120)),.line(Vec2(20,120)),.close])
    let segmented = outline([.move(Vec2(45,0)),.line(Vec2(45,65)),.line(Vec2(45,145))])
    var concaveScene = scene([concave,segmented])
    let cid = concaveScene.layers[0].id
    _ = try VectorBucket.apply(layerID:cid,seed:Vec2(30,80),gap:0,color:amber,mode:.linked,in:&concaveScene)
    _ = try VectorBucket.apply(layerID:cid,seed:Vec2(55,80),gap:0,color:blue,mode:.linked,in:&concaveScene)
    check(try VectorBucket.sample(layerID:cid,seed:Vec2(30,80),time:0,in:concaveScene).color == amber)
    check(try VectorBucket.sample(layerID:cid,seed:Vec2(55,80),time:0,in:concaveScene).color == blue)
    let dividerSlot = concaveScene.layers[0].art!.shapes.firstIndex { $0.bucketRole == .divider }!
    try PointGroupEdit.apply(layerID:cid,shape:dividerSlot,anchors:[],operation:.affine(scale:Vec2(1,1),rotation:0,
        shear:.zero,offset:Vec2(8,0)),time:1,keyed:true,in:&concaveScene)
    check(try VectorBucket.sample(layerID:cid,seed:Vec2(48,80),time:1,in:concaveScene).color == amber)
    let beforeFold = concaveScene
    try concaveScene.layers[0].keyPoint(PointRef(shape:dividerSlot,command:1,role:.anchor),to:Vec2(57,65),at:1)
    let hidden = try concaveScene.layers[0].vectorArt(at:1)!.resolvingBucketRegions()
    check(hidden.shapes.prefix(2).allSatisfy { $0.commands.isEmpty },"folded divider hides both paint slots")
    check(try ProjectFile.decode(JSONEncoder().encode(concaveScene)) == concaveScene)
    check(try beforeFold.layers[0].vectorArt(at:1)!.resolvingBucketRegions().shapes.prefix(2).allSatisfy { !$0.commands.isEmpty })
    var bow = scene([outline([.move(Vec2(20,20)),.line(Vec2(100,100)),.line(Vec2(20,100)),.line(Vec2(100,20)),.close]),segmented])
    let oldBow = bow
    reject { _ = try VectorBucket.apply(layerID:oldBow.layers[0].id,seed:Vec2(30,70),gap:0,color:amber,mode:.linked,in:&bow) }
    check(bow == oldBow,"self-intersection rejected atomically")
    print("PASS D15 live fills: \(checks-before) checks, 25 native + SVG samples, both sides, static bake, 9 px movement, reorder, archive, undo and atomic refusals")
}
try linkedBucketTests28()

// The seed at (120,77) lies to the right of the endpoints' chord but to
// the left of the actual bowed divider. Drive only its original handles.
func curvedLinkedBucketTests() throws {
    let before = checks
    let yellow = "#FBAA32", blue = "#1769CD"
    let a = Vec2(88,2), b = Vec2(88,152), u = Vec2(156,52), v = Vec2(156,102)
    let rect = [Vec2(20,20),Vec2(180,20),Vec2(180,140),Vec2(20,140)]
    let cubic = [PathCommand.move(a),.cubic(c1:u,c2:v,to:b)]
    func scene(_ rim:[Vec2], _ divider:[PathCommand]) -> Project {
        let art = VectorArt(shapes:[Shapes.polygon(rim),divider].map {
            VectorShape(fillHex:"#00000000",strokeHex:"#41628A",strokeWidth:4,commands:$0)
        })
        var p = Project(name:"曲线联动填色")
        p.canvasWidth = 240; p.canvasHeight = 160; p.fps = 24; p.duration = 2; p.transparentBackground = true
        p.layers = [Layer(name:"线稿",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)]
        return p
    }
    let app = AppModel()
    func fill(_ x:Double,_ color:String = "#FBAA32", _ mode:VectorBucket.Mode = .linked) throws {
        try app.fillVectorRegion(layerID:app.project.layers[0].id,seed:Vec2(x,77),gap:0,color:color,mode:mode)
    }
    func sample(_ q:Project,_ x:Double,_ t:Double = 0) throws -> String {
        try VectorBucket.sample(layerID:q.layers[0].id,seed:Vec2(x,77),time:t,in:q).color
    }
    for reversed in [false,true] {
        for invert in [false,true] {
            let rim = reversed ? Array(rect.reversed()) : rect
            let q = PathCommand.quad(control:Vec2(163,77),to:invert ? a : b)
            app.project = scene(rim,[.move(invert ? b : a),q])
            try fill(113)
            check(app.project.layers[0].art!.shapes[0].bucketRole == (invert ? .negative : .positive))
            check(try sample(app.project,113) == yellow)
            reject { try fill(54,blue) }
            try fill(160,blue)
            check(try sample(app.project,160) == blue)
            let both = app.project
            try fill(113,"",.bake)
            check(app.project.layers[0].art!.hasBucketRegions)
            try fill(160,"",.bake)
            check(!app.project.layers[0].art!.hasBucketRegions)
            check(app.project.layers[0].art!.shapes.prefix(2).allSatisfy { shape in
                shape.commands.contains { if case .quad = $0 { return true }; return false }
            })
            check(try sample(app.project,113) == yellow)
            check(try sample(app.project,160) == blue)
            app.project = both
            try fill(113,"#E3475F",.recolor)
            check(try sample(app.project,113) == "#E3475F")
            check(app.project.layers[0].art!.shapes[1].commands.isEmpty)
        }
    }
    var animated = scene(rect,cubic)
    try animated.layers[0].keyPoint(PointRef(shape:1,command:1,role:.controlOut),to:Vec2(44,52),at:1,easing:.linear)
    try animated.layers[0].keyPoint(PointRef(shape:1,command:1,role:.controlIn),to:Vec2(44,102),at:1,easing:.linear)
    app.project = animated
    try fill(120)
    let single = app.project
    check(single.layers[0].art!.shapes[0].bucketRole == .positive)
    check(app.history.undo(current:single,time:0)?.0 == animated,"one confirmation = one undo")
    try fill(165,blue)
    let pair = app.project
    reject { try fill(120,"",.bake) }
    check(app.project == pair)
    check(pair.layers[0].art!.shapes.prefix(2).allSatisfy({ $0.commands.isEmpty }))
    check(pair.layers[0].art!.shapes.suffix(2).map(\.commands) == animated.layers[0].art!.shapes.map(\.commands))
    check(pair.layers[0].pointAnimation?.keys == animated.layers[0].pointAnimation?.keys)
    let pack = out.appendingPathComponent("Linked-Curve.animuse-pack")
    try ProjectPack.save(pair,audioURL:nil,to:pack)
    let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
    check(reopened == pair)
    let html = HTMExport.encode(project:reopened,audio:nil,options:.init(fps:24))
    check(!html.isEmpty)
    try html.write(to:out.appendingPathComponent("Linked-Curve.html"),atomically:true,encoding:.utf8)
    for f in 0...24 {
        let t = reopened.frameClock.seconds(f)
        check(try sample(reopened,35,t) == yellow)
        check(try sample(reopened,165,t) == blue)
        guard let active = RenderInputs.pointFrame(layer:reopened.layers[0],pose:Pose(project:reopened,time:t))?.art else { fatalError("missing sampled curve") }
        let first = active.shapes[0].commands, second = active.shapes[1].commands
        guard case .cubic(let l1,let l2,let l3) = first[1],
              case .cubic(let r1,let r2,let r3) = second[1] else { fatalError("lost cubic") }
        near(first[0].endPoint!,r3); near(second[0].endPoint!,l3)
        near(l1,r2); near(l2,r1)
        for x in [l3,r3] {
            let phase = (x.y-2)/150
            let expected = 88.0 + 3.0 * phase * (1.0-phase) * (68.0-112.0*t)
            near(x,Vec2(expected,x.y))
        }
        check(abs(l3.y-20)<1e-6 && abs(r3.y-140)<1e-6)
        let svg = try StandaloneSVG.encode(reopened,time:t)
        try svg.write(to:out.appendingPathComponent("Linked-Curve-\(f).svg"))
    }
    check(try sample(reopened,120) == yellow)
    check(try sample(reopened,120,1) == blue)
    var hidden = pair
    try hidden.layers[0].keyPoint(PointRef(shape:3,command:1,role:.controlOut),to:Vec2(44,130),at:1)
    let blank = try hidden.layers[0].vectorArt(at:1)!.resolvingBucketRegions()
    check(blank.shapes.prefix(2).allSatisfy { $0.commands.isEmpty })
    let restored = try hidden.layers[0].vectorArt(at:0)!.resolvingBucketRegions()
    check(restored.shapes.prefix(2).allSatisfy { !$0.commands.isEmpty })
    // An unsupported request is atomic. No silent chord or fallback trace.
    let concave = [Vec2(20,20),Vec2(180,20),Vec2(160,80),Vec2(180,140),Vec2(20,140)]
    for invalid in [
        scene(concave,cubic),
        scene(rect,[.move(a),.quad(control:Vec2(160,80),to:Vec2(88,90))]),
        scene(rect,[.move(a),.cubic(c1:Vec2(80,118),c2:v,to:b)]),
        scene(rect,[.move(a),.quad(control:Vec2(500,77),to:b)]),
        scene(rect,[.move(a),.quad(control:u,to:v),.line(b)]),
        scene(rect,[.move(Vec2(0,0)),.quad(control:Vec2(100,100),to:Vec2(200,200))])
    ] {
        app.project = invalid
        reject { try fill(45) }
        check(app.project == invalid)
    }
    print("PASS D15 curved divider: \(checks-before) checks; quadratic orientations, cubic handles, directional selection, 25 frames and archive")
}
try curvedLinkedBucketTests()
