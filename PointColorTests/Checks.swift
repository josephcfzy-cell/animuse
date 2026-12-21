import Foundation

@main struct PointColorChecks {
    static var passed = 0
    static func check(_ result:Bool,_ note:String) {
        precondition(result,note)
        passed += 1
    }
    static func rejected(_ note:String,_ call:() throws -> Void) {
        do { try call(); preconditionFailure("accepted \(note)") }
        catch { passed += 1 }
    }

    @MainActor static func main() throws {
        let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        var base = Project(name:"Cinnabar and lime")
        base.canvasWidth = 396; base.canvasHeight = 240
        base.duration = 1; base.fps = 24; base.transparentBackground = true; base.loop = false
        let panel = VectorShape(fillHex:"#202020C0",strokeHex:"#F0F0F0",strokeWidth:2,
            commands:Shapes.rect(Rect(minX:24,minY:36,maxX:152,maxY:132)),opacity:0.75)
        let beacon = VectorShape(fillHex:"#101010",commands:Shapes.polygon([Vec2(208,29),Vec2(366,29),Vec2(244,163)]))
        let art = VectorArt(shapes:[panel,beacon])
        let jaw = Bone(name:"Topological hinge",head:Vec2(91,70),length:40)
        var paper = Layer(name:"灯面",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds,
                          boundBoneIDs:[jaw.id],bindingMode:.rigid)
        let p1 = PointRef(shape:0,command:1,role:.anchor)
        let p0 = PointRef(shape:0,command:0,role:.anchor)
        try paper.capturePointKey(at:0,easing:.easeInOut)
        try paper.keyPoint(p1,to:Vec2(144,55),at:0.75,easing:.linear)
        base.layers = [paper]; base.bones = [jaw]
        let vm = AppModel()
        vm.project = base
        func draft(_ shape:Int,_ slots:[Int],_ rgb:String?,_ weight:Double = 1) throws -> PointColorReview {
            try vm.previewPointColors(layer:paper.id,shape:shape,vertices:slots,
                                     pigment:rgb.map { .init(hex:$0,strength:weight) },
                                     epoch:vm.documentEpoch,revision:vm.revision)
        }
        func paint(_ shape:Int,_ slots:[Int],_ rgb:String?,_ weight:Double = 1) throws {
            try vm.commitPointColors(draft(shape,slots,rgb,weight))
        }
        let preview = try draft(0,[0,3],"#FF2020")
        check(vm.project == base && !vm.history.canUndo,"preview must not publish pigments")
        vm.scrub(to:0.25)
        rejected("stale by playhead") { try vm.commitPointColors(preview) }
        vm.scrub(to:0)
        try vm.commitPointColors(preview)
        check(vm.project == preview.output && vm.history.undoStack.count == 1,"native controller committed just this preview")
        vm.undo(); check(vm.project == base && vm.history.canRedo,"one undo clears both selected vertices")
        vm.redo(); check(vm.project == preview.output,"redo restores the exact pigment draft")
        try paint(0,[1],"#20FF20",0.5)
        try paint(0,[2],"#2020FF")
        try paint(1,[0],"#FF0000"); try paint(1,[1],"#00FF00"); try paint(1,[2],"#0000FF")
        let colored = vm.project
        let shape = colored.layers[0].art!.shapes[0]
        let source = colored.layers[0]
        check(shape.commands == panel.commands && shape.strokeHex == panel.strokeHex &&
              shape.strokeWidth == panel.strokeWidth && shape.fillHex == panel.fillHex &&
              shape.opacity == panel.opacity,"point colour does not masquerade as outline or base fill")
        check(source.pointAnimation == paper.pointAnimation && source.boundBoneIDs == paper.boundBoneIDs,
              "point positions, their easing and existing bone unchanged")
        check(shape.pointColors?.vertices.map { $0?.strength } == [1,0.5,1,1],"independent point strengths")
        let tex = PointColorSurface(shape)!
        try tex.png.write(to:out.appendingPathComponent("sourcePigment.png"))
        check(tex.rgb.count == 97*97*3 && tex.png.count < 30_000,"bounded portable texture size")
        for bad in [[1,1],[4],[-1],[],[Int.max]] {
            rejected("invalid vertex subset \(bad)") { _ = try draft(0,bad,"#FF2200") }
        }
        for value in [0,1.01,Double.nan,Double.infinity] {
            rejected("invalid strength \(value)") { _ = try draft(0,[1],"#FF2200",value) }
        }
        for hex in ["#ABC","#ABCD1234","#XXCCFF","https://example.invalid/test"] {
            rejected("invalid RGB") { _ = try draft(0,[1],hex) }
        }
        check(vm.project == colored && vm.history.undoStack.count == 6,"bad input is atomic")
        let prior = vm.revision
        vm.mutate(label:"Fold the painted outline",coalesce:0) { p in
            try! p.layers[0].keyPoint(p0,to:Vec2(130,150),at:0.75,easing:.linear)
        }
        check(vm.project == colored && vm.revision == prior,"folded key is rejected before history")
        vm.mutate(label:"Unsupported overshoot",coalesce:0) { p in
            p.layers[0].pointAnimation?.keys[0].easing = .easeOutElastic
        }
        check(vm.project == colored && vm.revision == prior,"overshoot of painted points is atomic")
        // Both ends are convex; reversing two pairs collapses the middle.
        vm.mutate(label:"Cross ordered vertices in-between",coalesce:0) { p in
            let first = p.layers[0].pointAnimation!.keys[0].positions
            p.layers[0].pointAnimation!.keys[1].positions = Array(first[2..<4])+Array(first[0..<2])+Array(first[4...])
        }
        check(vm.project == colored && vm.revision == prior,"analytic in-between collapse cannot corrupt draft")
        rejected("topology cannot guess painted vertices after splitting") {
            var q = colored
            _ = try VectorAuthoring.apply(layerID:paper.id,shape:0,operation:.split(command:1,t:0.5),time:0,keyed:false,in:&q)
            try ProjectFile.validate(q)
        }
        try paint(0,[1],nil)
        check(vm.project.layers[0].art?.shapes[0].pointColors?.vertices[1] == nil &&
              vm.project.layers[0].art?.shapes[0].pointColors?.vertices[2] == .init(hex:"#2020FF",strength:1),
              "clearing one restores base colour just at that vertex")
        vm.undo()
        check(vm.project == colored,"clear undo independently")
        try paint(0,[0,1,2,3],nil); try paint(1,[0,1,2],nil)
        check(vm.project == base,"clearing every pigment restores original vector document")
        vm.undo(); vm.undo()
        check(vm.project == colored,"undo both scopes")
        let pack = out.appendingPathComponent("PointColours.animuse-pack")
        try ProjectPack.save(vm.project,audioURL:nil,to:pack)
        let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
        check(reopened == colored,"archive preserves editable anchor picks and motion")
        struct LegacyVector:Codable { let shapes:[VectorShape]; let bounds:Rect }
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        _ = try decoder.decode(LegacyVector.self,from:encoder.encode(art))
        rejected("old vector reader must not flatten a coloured shape") {
            _ = try decoder.decode(LegacyVector.self,from:encoder.encode(reopened.layers[0].art!))
        }
        var forged = try JSONSerialization.jsonObject(with:encoder.encode(reopened.layers[0].art!)) as! [String:Any]
        forged["shapes"] = forged.removeValue(forKey:"pointColoredShapesV1")
        rejected("normal shape key cannot hide colored geometry") {
            _ = try decoder.decode(VectorArt.self,from:JSONSerialization.data(withJSONObject:forged))
        }
        rejected("Moho preflight stops before output") { try MohoPreflight.checkLiveBuckets(reopened) }
        var projection = reopened
        try Camera3DEdit.enable(true).apply(to:&projection,at:0)
        check(HTMExport.encode(project:projection,audio:nil).isEmpty,"perspective web preflight")
        rejected("perspective standalone preflight") { try StandaloneSVG.check(projection) }
        rejected("perspective direct still cannot flatten colours") { _ = try StandaloneSVG.encode(projection,time:0) }
        var long = reopened; long.duration = 60
        rejected("exact webpage enforces bounded per-frame images") { _ = try HTMExport.exactFrameCount(for:long) }
        check(HTMExport.encode(project:long,audio:nil,options:.init(fps:24,everySourceFrame:true)).isEmpty,
              "oversized HTML returned no partial output")
        func render(_ name:String,_ p:Project,_ frames:[Int]) throws {
            let root = out.appendingPathComponent(name,isDirectory:true)
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
            let html = HTMExport.encode(project:p,audio:nil,options:.init(fps:24,everySourceFrame:true))
            check(!html.isEmpty,"real browsable HTML")
            try html.write(to:root.appendingPathComponent("proof.html"),atomically:true,encoding:.utf8)
            for f in frames { try StandaloneSVG.encode(p,time:p.frameClock.seconds(f)).write(to:root.appendingPathComponent("\(f).svg")) }
        }
        try render("art",reopened,[0,6,12,18,23])
        var mask = reopened
        mask.layers[0].visible = false
        let solid = VectorArt(shapes:[VectorShape(fillHex:"#2288CC",commands:Shapes.rect(
            Rect(minX:15,minY:15,maxX:384,maxY:188)))])
        var plate = Layer(name:"Masked",kind:.vector,order:2,art:solid,bounds:solid.bounds)
        plate.maskLayerID = paper.id
        mask.layers.append(plate)
        try ProjectFile.validate(mask)
        try render("mask",mask,[0,12,23])
        mask.layers[0].art = base.layers[0].art
        try render("mask-baseline",mask,[0,12,23])
        var nested = reopened
        let folder = Layer(name:"Isolated color alpha",kind:.group,order:1,visible:false,childIDs:[paper.id])
        var group = folder
        group.isolatedGroup = true
        nested.layers[0].parentID = group.id
        plate.installMaskStack([MaskStencil(source:group.id,composited:true)])
        nested.layers += [group,plate]
        try ProjectFile.validate(nested)
        try render("composite",nested,[0,12,23])
        nested.layers[0].art = base.layers[0].art
        try render("composite-baseline",nested,[0,12,23])

        // Existing live instances inherit the baked texture input from their
        // own source branch; a private position edit may never change the
        // original fill or accidentally select a sibling's paint.
        var cast = reopened
        var root = Layer(name:"Fixture rig",kind:.group,order:1)
        root.childIDs = [paper.id]; cast.layers[0].parentID = root.id; cast.layers.append(root)
        let a = try cast.makeRigReference(to:root.id), b = try cast.makeRigReference(to:root.id)
        let aID = cast.liveRigReferences.first(where:{ $0.groupID == a })!.layers[paper.id]!
        let bID = cast.liveRigReferences.first(where:{ $0.groupID == b })!.layers[paper.id]!
        let uneditedCast = cast
        try cast.editRigReferencePoint(a,sourceLayer:paper.id,edit:.key(point:p1,frame:12,delta:Vec2(-5,2)))
        check(cast.layer(aID)?.pointAnimation != cast.layer(bID)?.pointAnimation &&
              cast.layer(paper.id) == uneditedCast.layer(paper.id) &&
              cast.layer(aID)?.art?.shapes.map(\.pointColors) == cast.layer(bID)?.art?.shapes.map(\.pointColors),
              "private geometry does not overwrite point pigments in the source or other take")
        let recast = try ProjectFile.decode(JSONEncoder().encode(cast))
        check(!HTMExport.encode(project:recast,audio:nil).isEmpty,"paint and private instance keys reload together")
        var thin = base
        let ribbonArt = VectorArt(shapes:[VectorShape(fillHex:"#000000",commands:Shapes.rect(
            Rect(minX:56,minY:90,maxX:260,maxY:94)))])
        let ribbon = Layer(name:"Four-pixel rigid ribbon",kind:.vector,art:ribbonArt,pivot:ribbonArt.bounds.center,
                           bounds:ribbonArt.bounds,boundBoneIDs:[jaw.id],bindingMode:.rigid)
        thin.layers = [ribbon]; thin.bones[0].head = Vec2(120,120)
        thin.bones[0].anim.rotation.setKey(time:0,value:0,easing:.easeInOut)
        thin.bones[0].anim.rotation.setKey(time:0.75,value:45,easing:.linear)
        try PointColors.apply(layer:ribbon.id,shape:0,vertices:[0,3],paint:.init(hex:"#FF0000",strength:1),in:&thin)
        try PointColors.apply(layer:ribbon.id,shape:0,vertices:[1,2],paint:.init(hex:"#0000FF",strength:1),in:&thin)
        let diagonalPose = VectorPointPose(layer:thin.layers[0],pose:Pose(project:thin,time:0.75))!.posed.shapes[0]
        check(PointColors.anchors(diagonalPose) == nil && PointColorSurface(diagonalPose) != nil,
              "the old bbox conditioning rejects a 4-px diagonal; canonical basis preserves colour")
        try render("thin-rotation",thin,[0,6,12,18,23])
        print("PASS PointColorChecks \(passed): native preview/commit/undo; scoped paints, geometry, archive and export limits.")
    }
}
