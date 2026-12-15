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
