import Foundation

func sharedLineWidthLegacyChecks() throws {
    // Pre-field archive: optional provenance must stay absent and not turn
    // ordinary local pressure stops into Moho-relative ones.
    let original = Data("""
      {"id":"5D80E537-84E2-4BA5-8331-A3E4F2BC5B2C","name":"Ordinary",
       "values":{"width":4},"revision":"4F369AA5-D102-45F8-A03C-7664428B78B1","history":[]}
      """.utf8)
    let style = try JSONDecoder().decode(SharedStyle.self,from:original)
    check(style.mohoLineWidth == nil)
    let packed = try StylePack(styles:[style])
    let read = try StylePack.read(packed.bytes())
    check(read.styles == [style])
    let bounds = Rect(minX:20,minY:20,maxX:80,maxY:70)
    var outline = VectorShape(fillHex:"#FFFF00",strokeHex:"#092A39",strokeWidth:4,commands:Shapes.rect(bounds))
    outline.styleLinks = StyleLinks(width:style.id)
    var ink = InkProfile()
    ink.stops = [.init(command:0,width:2,hex:"#092A39",time:nil)]
    outline.ink = ink
    let art = VectorArt(shapes:[outline])
    var p = Project()
    p.styleLibrary = [style]
    p.layers = [Layer(name:"Outline",kind:.vector,art:art,bounds:art.bounds)]
    let report = try StyleBook.apply(.update(style.id,StyleValues(width:7)),in:&p)
    check(report.changed == 1 && p.layers[0].art?.shapes[0].strokeWidth == 7)
    check(p.layers[0].art?.shapes[0].ink == ink,"generic styled pressure was rescaled")
    var ordinary = p
    try VectorOutlineEdit.apply(layer:ordinary.layers[0].id,shape:0,colorHex:nil,strokeWidth:3,in:&ordinary)
    check(ordinary.layers[0].art?.shapes[0].strokeWidth == 3 && ordinary.layers[0].art?.shapes[0].ink == ink,
          "ordinary outline width edit must preserve absolute pressure")
    print("PASS ordinary legacy width archive decodes and preserves independently authored pressure")
}

func sharedCourseWidthChecks(_ root:URL) throws {
    let src = root.appendingPathComponent("Kusi.moho")
    let original = try MohoExchange.readSource(src)
    let draft = try MohoExchange.load(src)
    let p = draft.project
    let styleID = UUID(uuidString:"9fdea980-6b4a-46e5-ac99-27bb252bd29a")!
    guard let w = p.sharedStyles.first, let originalWidth = w.values.width else {
        fatalError("Missing source UUID shared width")
    }
    check(p.sharedStyles.count == 1 && w.id == styleID && w.name == "Line1" && w.mohoLineWidth == true)
    try localWidthChecks(source:src,project:p,styleID:styleID)
    try selectedMohoWidthChecks(source:src,project:p,styleID:styleID)
    try isolatedMohoStrokeChecks(source:src,project:p,styleID:styleID)
    try localSolidMohoFillChecks(source:src,cans:root.appendingPathComponent("Cans.moho"))
    try unstyledMohoPenChecks(root.appendingPathComponent("Cans.moho"))
    try combinedMohoPenChecks(src)
    try mohoStrokeExposureChecks(root)
    try mohoVisibilityChecks(root)
    try mohoFillAnimationChecks(root)
    try mohoInkEdgeChecks(root)
    try mohoSmartPositionChecks(root)
    try mohoSparseEndpointChecks(root)
    try mohoCyclicRotationChecks(root)
    near(originalWidth,0.004167*1080)
    let wanted = p.layers.flatMap { layer in
        (layer.art?.shapes ?? []).enumerated().compactMap { i,s in
            s.styleLinks?.width == styleID ? (layer.id,i,s) : nil
        }
    }
    check(wanted.count == 48 && StyleBook.counts(in:p)[styleID] == 48)
    check(wanted.filter { $0.2.ink?.stops.isEmpty == false }.count == 6)
    let neutral = try MohoOverlay.preview(p,original:src)
    check(neutral.receipt.changedValues == 0)
    let neutralJSON = try MohoExchange.prepared(neutral.output.bytes).0
    let sourceJSON = try MohoExchange.prepared(original).0
    check(neutralJSON == sourceJSON)

    let width = p.canvasHeight * 0.00625
    var edited = p
    let result = try StyleBook.apply(.update(styleID,StyleValues(width:width)),in:&edited)
    check(result.changed == 48 && result.layers >= 8)
    let pack = work.appendingPathComponent("Private-Line1.animuse-pack")
    try ProjectPack.save(edited,audioURL:nil,to:pack)
    let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
    check(edited == reopened)
    let proof = try MohoOverlay.preview(reopened,original:src)
    check(proof.receipt.changedValues == 1 && proof.receipt.changes.count == 1)
    let path = work.appendingPathComponent("Private-Kusi-line1.moho")
    try proof.output.bytes.write(to:path)
    try JSONEncoder().encode(proof.receipt).write(to:work.appendingPathComponent("Private-Kusi-line1.receipt.json"))
    let copy = try MohoExchange.load(path).project
    let unchanged = try MohoExchange.readSource(src)
    check(unchanged == original)
    var pressure = 0, list = [String:[Int]]()
    for (layer,j,from) in wanted {
        guard let to = copy.layer(layer)?.art?.shapes[j], let edit = edited.layer(layer)?.art?.shapes[j] else {
            fatalError("Missing imported contour")
        }
        near(from.strokeWidth,originalWidth); near(to.strokeWidth,width)
        check(to.styleLinks?.width == styleID && to.strokeHex == from.strokeHex &&
              to.fillHex == from.fillHex && to.commands == from.commands)
        let a = from.ink?.stops ?? [], b = to.ink?.stops ?? [], c = edit.ink?.stops ?? []
        check(a.count == b.count && b.count == c.count)
        for (old,(next,authored)) in zip(a,zip(b,c)) {
            near(old.width/originalWidth,next.width/width)
            near(next.width,authored.width)
            check(old.command == next.command && old.time == next.time && old.hex == next.hex)
            pressure += 1
        }
        list[layer.uuidString.lowercased(),default:[]].append(j)
    }
    try JSONEncoder().encode(list).write(to:work.appendingPathComponent("Private-Kusi-line1.uses.json"))
    let again = try MohoOverlay.preview(copy,original:path)
    check(again.receipt.changedValues == 0)
    let unchangedJSON = try MohoExchange.prepared(again.output.bytes).0
    let outputJSON = try MohoExchange.prepared(proof.output.bytes).0
    check(unchangedJSON == outputJSON)
    print("PASS real Kusi UUID line width: original > edit48 > pack > one scalar overlay > reopen, \(pressure) proportional pressure stops")

    if ProcessInfo.processInfo.environment["MOHO_PIXELS"] == "1" {
        try saveHTML(p,"Private-Line1-Source")
        try saveHTML(edited,"Private-Line1-Target")
        try saveHTML(copy,"Private-Line1-Readback")
    }

    // Use the official document structure but add one controlled local
    // override or a conflicting secondary lookup. Never export these files.
    let document = try MohoExchange.prepared(original).1
    func seed(_ rows:[MohoExchange.Object], changed:inout Bool, ambiguous:Bool) -> [MohoExchange.Object] {
        rows.map { input in
            var row = input
            if !changed,var mesh = row["mesh"] as? MohoExchange.Object,
               var shapes = mesh["shapes"] as? [MohoExchange.Object],
               let i = shapes.firstIndex(where:{ MohoReader.primaryWidthOwner($0) == styleID }),
               var paint = shapes[i]["style"] as? MohoExchange.Object {
                if ambiguous {
                    shapes[i]["inherited_style2_name"] = "Other"
                } else {
                    paint["define_line_width"] = true
                    shapes[i]["style"] = paint
                }
                mesh["shapes"] = shapes; row["mesh"] = mesh; changed = true
            }
            if let children = row["layers"] as? [MohoExchange.Object] {
                row["layers"] = seed(children,changed:&changed,ambiguous:ambiguous)
            }
            return row
        }
    }
    for ambiguous in [false,true] {
        var dirty = document, touched = false
        dirty["layers"] = seed(document["layers"] as! [MohoExchange.Object],changed:&touched,ambiguous:ambiguous)
        check(touched)
        let local = work.appendingPathComponent("Private-Line1-(ambiguous).moho")
        try MohoExchange.archive(JSONSerialization.data(withJSONObject:dirty)).write(to:local)
        var edit = try MohoExchange.load(local).project
        check(StyleBook.counts(in:edit)[styleID] == 47)
        let changed = try StyleBook.apply(.update(styleID,StyleValues(width:width)),in:&edit)
        check(changed.changed == 47)
        if ambiguous {
            do { _ = try MohoOverlay.preview(edit,original:local); fatalError("Ambiguous dual style was rewritten") }
            catch MohoOverlay.Failure.dependency {}
        } else {
            let protected = try MohoOverlay.preview(edit,original:local)
            check(protected.receipt.changedValues == 1)
        }
    }
    print("PASS explicit local width wins; two-style ambiguity prevents global overlay")
}

// Same document, independently selected original at every handoff. No
// source document, derivative or provider credentials are in the fixture.
private func localWidthChecks(source:URL,project p:Project,styleID:UUID) throws {
    guard let nose = p.layers.first(where:{ $0.name == "nose" }),
          let first = nose.art?.shapes.first, let originalPressure = first.ink?.stops,
          originalPressure.count == 3 else { fatalError("Kusi nose fixture drifted") }
    func count(_ q:Project) -> Int { StyleBook.counts(in:q)[styleID] ?? 0 }
    func shape(_ q:Project) -> VectorShape { q.layer(nose.id)!.art!.shapes[0] }
    var protected = p
    try StyleBook.apply(.detach(nose.id,0,[.width]),in:&protected)
    let only = try MohoOverlay.preview(protected,original:source)
    check(only.receipt.changedValues == 2 && count(only.output.preview.project) == 47)
    check(shape(only.output.preview.project).ink == first.ink)
    let change = try StyleBook.apply(.update(styleID,StyleValues(width:6.75)),in:&protected)
    check(change.changed == 47 && count(protected) == 47)
    try StyleBook.apply(.rename(styleID,"雨墨"),in:&protected)
    check(shape(protected).strokeWidth == first.strokeWidth && shape(protected).ink == first.ink)
    let pack = work.appendingPathComponent("Private-Moho-Local.animuse-pack")
    try ProjectPack.save(protected,audioURL:nil,to:pack)
    let stored = try ProjectPack.load(Data(contentsOf:pack)).0
    check(stored == protected)
    let preview = try MohoOverlay.preview(stored,original:source)
    check(preview.receipt.changedValues == 4 && preview.receipt.changes.count == 3)
    check(preview.receipt.changes.contains(where:{ $0.contains("47 个继承轮廓") }))
    let output = work.appendingPathComponent("Private-Moho-Local.moho")
    try preview.output.bytes.write(to:output)
    try JSONEncoder().encode(preview.receipt).write(to:work.appendingPathComponent("Private-Moho-Local.json"))
    let read = try MohoExchange.load(output).project
    check(read.sharedStyles.first?.name == "雨墨" && read.sharedStyles.first?.id == styleID)
    check(count(read) == 47 && shape(read).styleLinks?.width == nil)
    near(shape(read).strokeWidth,first.strokeWidth)
    check(shape(read).ink == first.ink)
    for l in p.layers {
        for (i,a) in (l.art?.shapes ?? []).enumerated() {
            let b = read.layer(l.id)!.art!.shapes[i]
            let follows = a.styleLinks?.width == styleID && l.id != nose.id
            near(b.strokeWidth,follows ? 6.75 : a.strokeWidth)
            check(b.strokeHex == a.strokeHex && b.fillHex == a.fillHex && a.commands == b.commands)
            check(b.styleLinks?.width == (follows ? styleID : nil))
        }
    }
    var relink = read
    try StyleBook.apply(.link(nose.id,0,styleID,[.width]),in:&relink)
    let linked = try MohoOverlay.preview(relink,original:output)
    check(linked.receipt.changedValues == 1 && count(linked.output.preview.project) == 48)
    try linked.output.bytes.write(to:work.appendingPathComponent("Private-Moho-Restored.moho"))
    let rejoined = shape(linked.output.preview.project)
    near(rejoined.strokeWidth,6.75)
    check(rejoined.ink?.stops.count == 3)
    for (prior,new) in zip(originalPressure,rejoined.ink!.stops) {
        near(prior.width/first.strokeWidth,new.width/6.75)
        check(prior.command == new.command && prior.time == new.time && prior.hex == new.hex)
    }
    if ProcessInfo.processInfo.environment["MOHO_PIXELS"] == "1" {
        try saveHTML(protected,"Private-Moho-HeldTarget")
        try saveHTML(read,"Private-Moho-HeldReadback")
        try saveHTML(linked.output.preview.project,"Private-Moho-RestoredReadback")
    }
    // The opposite action order freezes the NEW width, not the stale
    // fallback embedded in the original Moho mesh.
    var reverse = p
    try StyleBook.apply(.update(styleID,StyleValues(width:6.75)),in:&reverse)
    try StyleBook.apply(.detach(nose.id,0,[.width]),in:&reverse)
    let fixed = try MohoOverlay.preview(reverse,original:source)
    check(fixed.receipt.changedValues == 3 && count(fixed.output.preview.project) == 47)
    near(shape(fixed.output.preview.project).strokeWidth,6.75)
    // Detached point pressure is still native relative data. Refuse to
    // publish unrelated local pressure edits as if they were overrides.
    var forged = protected
    let n = forged.layerIndex(nose.id)!
    forged.layers[n].art!.shapes[0].ink!.stops[0].width += 0.25
    rejected { _ = try MohoOverlay.preview(forged,original:source) }
    // Link to an unrelated outline without an original selector: native
    // editing is fine, but it cannot invent or rewrite an owner on export.
    let unowned = p.layers.first(where:{ l in
        l.art?.shapes.contains(where:{ $0.styleLinks == nil && $0.strokeHex != nil && $0.strokeWidth > 0 }) == true
    })
    guard let l = unowned, let j = l.art?.shapes.firstIndex(where:{
        $0.styleLinks == nil && $0.strokeHex != nil && $0.strokeWidth > 0
    }) else { fatalError("Kusi missing unowned outline") }
    var wrong = p
    try StyleBook.apply(.link(l.id,j,styleID,[.width]),in:&wrong)
    rejected { _ = try MohoOverlay.preview(wrong,original:source) }
    // Even an unresolved legacy name outside the editable layers could
    // silently acquire or lose a target on rename.
    for name in ["LINE1","雨墨"] {
        var raw = try MohoExchange.prepared(MohoExchange.readSource(source)).1
        raw["opaque"] = [["inherited_style2_name":name]]
        let unsafe = work.appendingPathComponent("Private-Ambiguous-Rename.moho")
        try MohoExchange.archive(JSONSerialization.data(withJSONObject:raw)).write(to:unsafe)
        var bad = try MohoExchange.load(unsafe).project
        try StyleBook.apply(.rename(styleID,"雨墨"),in:&bad)
        do { _ = try MohoOverlay.preview(bad,original:unsafe); fatalError("legacy name lookup changed") }
        catch MohoOverlay.Failure.dependency {}
    }
    // All local overrides must not strand the source UUID. The last
    // project-wide link can be restored after a real archive re-open.
    var all = p
    for layer in p.layers {
        for (i,s) in (layer.art?.shapes ?? []).enumerated() where s.styleLinks?.width == styleID {
            try StyleBook.apply(.detach(layer.id,i,[.width]),in:&all)
        }
    }
    let allCopy = try MohoOverlay.preview(all,original:source)
    let allFile = work.appendingPathComponent("Private-Moho-AllLocal.moho")
    try allCopy.output.bytes.write(to:allFile)
    var one = try MohoExchange.load(allFile).project
    check(count(one) == 0 && one.sharedStyles.first?.id == styleID)
    try StyleBook.apply(.update(styleID,StyleValues(width:6.75)),in:&one)
    try StyleBook.apply(.link(nose.id,0,styleID,[.width]),in:&one)
    let restoredOne = try MohoOverlay.preview(one,original:allFile)
    check(restoredOne.receipt.changedValues == 2 && count(restoredOne.output.preview.project) == 1)
    near(shape(restoredOne.output.preview.project).strokeWidth,6.75)
    print("PASS Kusi width overrides: hold one nose + rename + edit 47, restore 48 with 3 pressures, all-local roundtrip, one-use restoration, mismatched pressure refused")
}

// The requested new width, rather than just a freeze at the existing width,
// travels through the original Moho percentage-valued point pressure curve.
private func selectedMohoWidthChecks(source:URL,project p:Project,styleID:UUID) throws {
    let sourceBytes = try MohoExchange.readSource(source)
    let n = p.layers.firstIndex(where:{ $0.name == "nose" })!
    let id = p.layers[n].id
    let original = p.layers[n].art!.shapes[0], width = 13.5
    guard let stops = original.ink?.stops, stops.count == 3, original.styleLinks?.width == styleID
    else { fatalError("Kusi selected width fixture drifted") }
    var q = p
    try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:nil,strokeWidth:width,in:&q)
    check(q.sharedStyles == p.sharedStyles && StyleBook.counts(in:q)[styleID] == 47)
    var expected = original
    expected.strokeWidth = width
    for j in stops.indices { expected.ink!.stops[j].width *= width/original.strokeWidth }
    check(q.layers[n].art?.shapes[0] == expected)
    check(q.layers[n].art?.shapes.dropFirst() == p.layers[n].art?.shapes.dropFirst())
    var unchanged = q
    unchanged.layers[n] = p.layers[n]
    check(unchanged == p)
    let feedback = try MohoOverlay.preview(q,original:source)
    check(feedback.receipt.changedValues == 2 && feedback.receipt.changes.count == 1)
    let derivative = work.appendingPathComponent("Private-Moho-SelectedWidth.moho")
    try feedback.output.bytes.write(to:derivative)
    try JSONEncoder().encode(feedback.receipt).write(to:work.appendingPathComponent("Private-Moho-SelectedWidth.json"))
    let reopened = try MohoExchange.load(derivative).project
    let shape = reopened.layers[n].art!.shapes[0]
    check(shape.strokeHex == original.strokeHex && shape.fillHex == original.fillHex
          && shape.commands == original.commands && shape.styleLinks == nil)
    near(shape.strokeWidth,width)
    check(shape.ink?.stops.count == 3)
    for (a,b) in zip(stops,shape.ink!.stops) {
        near(a.width/original.strokeWidth,b.width/width)
        check(a.command == b.command && a.hex == b.hex && a.time == b.time)
    }
    check(reopened.sharedStyles == p.sharedStyles && StyleBook.counts(in:reopened)[styleID] == 47)
    let stillOriginal = try MohoExchange.readSource(source)
    check(stillOriginal == sourceBytes)
    if ProcessInfo.processInfo.environment["MOHO_PIXELS"] == "1" {
        try saveHTML(q,"Private-Moho-SelectedWidthTarget")
        try saveHTML(reopened,"Private-Moho-SelectedWidthReadback")
    }
    for value in [0,0.009] {
        var invalid = p
        do {
            try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:"#123456",strokeWidth:value,in:&invalid)
            fatalError("nonpositive Moho outline working width accepted")
        } catch VectorOutlineEdit.Failure.relativeWidth {}
        check(invalid == p,"failed shape edit changed color, width or links")
    }
    var tooWide = p
    tooWide.layers[n].art!.shapes[0].ink!.stops[0].width = 511
    let pressureBaseline = tooWide
    do {
        try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:nil,strokeWidth:13.5,in:&tooWide)
        fatalError("oversized pressure accepted")
    } catch VectorOutlineEdit.Failure.relativeWidth {}
    check(tooWide == pressureBaseline)
    var frozen = p
    // Test actual animated pressure entries as well as real-file static
    // entries. Tuples (time, command, color) and reveal keys stay untouched.
    var live = frozen.layers[n].art!.shapes[0].ink!
    let j = live.stops[0].command
    live.stops.insert(.init(command:j,width:0,hex:"#010203",time:0.5),at:1)
    live.stops.insert(.init(command:j,width:9,hex:"#050607",time:1.0),at:2)
    live.keys = [.init(time:0.5,start:0.2,end:0.8,widthScale:1)]
    frozen.layers[n].art!.shapes[0].ink = live
    try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:nil,strokeWidth:width,in:&frozen)
    let changed = frozen.layers[n].art!.shapes[0].ink!
    check(changed.keys == live.keys && changed.hiddenEdges == live.hiddenEdges)
    for (a,b) in zip(live.stops,changed.stops) {
        near(a.width/original.strokeWidth,b.width/width)
        check(a.time == b.time && a.command == b.command && a.hex == b.hex)
    }
    print("PASS Kusi native selected width 4.50036→13.5, 3 pressure ratios, 47 shared users; zero/overflow atomically refused")
    try repeatedMohoWidthChecks(source:derivative,original:source,project:reopened,styleID:styleID)
}


// Exact derivative proof: keep its existing explicit override flag and
// original owner, and change only the pre-existing local width scalar.
func repeatedMohoWidthChecks(source:URL,original:URL,project p:Project,styleID:UUID) throws {
    let originalBytes = try MohoExchange.readSource(source)
    let n = p.layers.firstIndex(where:{ $0.name == "nose" })!
    let id = p.layers[n].id
    let old = p.layers[n].art!.shapes[0], width = 3.375
    guard old.strokeWidth == 13.5, old.styleLinks?.width == nil, let pressure = old.ink?.stops, pressure.count == 3,
          StyleBook.counts(in:p)[styleID] == 47 else { fatalError("Kusi override derivative drifted") }
    var q = p
    try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:nil,strokeWidth:width,preservingPressureRatio:true,in:&q)
    var expected = old
    expected.strokeWidth = width
    for j in pressure.indices { expected.ink!.stops[j].width *= width/old.strokeWidth }
    check(q.layers[n].art?.shapes[0] == expected && q.sharedStyles == p.sharedStyles &&
          StyleBook.counts(in:q)[styleID] == 47)
    var unchanged = q
    unchanged.layers[n] = p.layers[n]
    check(unchanged == p)
    let written = try MohoOverlay.preview(q,original:source)
    check(written.receipt.changedValues == 1 && written.receipt.changes.count == 1
          && written.receipt.changes[0].contains("更新本地线宽"))
    let output = work.appendingPathComponent("Private-Moho-RepeatedWidth.moho")
    try written.output.bytes.write(to:output)
    try JSONEncoder().encode(written.receipt).write(to:work.appendingPathComponent("Private-Moho-RepeatedWidth.json"))
    let read = try MohoExchange.load(output).project
    let shape = read.layers[n].art!.shapes[0]
    check(shape.strokeHex == old.strokeHex && shape.styleLinks == nil && shape.commands == old.commands &&
          shape.ink?.stops.count == pressure.count && read.sharedStyles == p.sharedStyles)
    near(shape.strokeWidth,width)
    for (a,b) in zip(pressure,shape.ink!.stops) {
        near(a.width/old.strokeWidth,b.width/width)
        check(a.command == b.command && a.hex == b.hex && a.time == b.time)
    }
    let stable = try MohoExchange.readSource(source)
    check(stable == originalBytes)
    if ProcessInfo.processInfo.environment["MOHO_PIXELS"] == "1" {
        try saveHTML(q,"Private-Moho-RepeatedWidthTarget")
        try saveHTML(read,"Private-Moho-RepeatedWidthReadback")
    }
    // A guessed ratio (the default absolute mode), another file, or a
    // changed pressure key must not be presented as a faithful handoff.
    var absolute = p
    try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:nil,strokeWidth:width,in:&absolute)
    check(absolute.layers[n].art!.shapes[0].ink == old.ink)
    rejected { _ = try MohoOverlay.preview(absolute,original:source) }
    rejected { _ = try MohoOverlay.preview(q,original:original) }
    var mismatch = q
    mismatch.layers[n].art!.shapes[0].ink!.stops[0].width += 0.5
    rejected { _ = try MohoOverlay.preview(mismatch,original:source) }
    var differentlyColored = q
    differentlyColored.layers[n].art!.shapes[0].strokeHex = "#AABBCC"
    rejected { _ = try MohoOverlay.preview(differentlyColored,original:source) }
    // Keep the real contour and rest of the course file. These two exact
    // source-side mutations exercise independent reasons to fail closed.
    typealias Raw = MohoExchange.Object
    func replaceSelectedMesh(_ rows:[Raw], modify:(inout Raw)->Void) -> [Raw] {
        rows.map { source in
            var row = source
            if (row["uuid"] as? String).flatMap(UUID.init(uuidString:)) == id, var mesh = row["mesh"] as? Raw {
                modify(&mesh); row["mesh"] = mesh
            } else if let children = row["layers"] as? [Raw] {
                row["layers"] = replaceSelectedMesh(children,modify:modify)
            }
            return row
        }
    }
    for clipped in [false,true] {
        var document = try MohoExchange.prepared(originalBytes).1
        document["layers"] = replaceSelectedMesh(document["layers"] as! [Raw]) { mesh in
            if clipped {
                var points = mesh["points"] as! [Raw]
                var width = points[0]["width"] as! Raw
                width["val"] = [64.0]
                points[0]["width"] = width; mesh["points"] = points
            } else {
                var shapes = mesh["shapes"] as! [Raw]
                shapes[0]["inherited_style2_name"] = "Unverified second selector"
                mesh["shapes"] = shapes
            }
        }
        let unsafe = work.appendingPathComponent("Private-Moho-RepeatedWidth-Refused-\(clipped).moho")
        try MohoExchange.archive(JSONSerialization.data(withJSONObject:document)).write(to:unsafe)
        var forged = try MohoExchange.load(unsafe).project
        if clipped {
            check(forged.layer(id)?.art?.shapes[0].ink?.stops.contains(where:{ $0.width == 512 }) == true)
        }
        try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:nil,strokeWidth:width,preservingPressureRatio:true,in:&forged)
        rejected { _ = try MohoOverlay.preview(forged,original:unsafe) }
    }
    var restore = read
    try StyleBook.apply(.link(id,0,styleID,[.width]),in:&restore)
    let back = try MohoOverlay.preview(restore,original:output)
    check(back.receipt.changedValues == 1 && StyleBook.counts(in:back.output.preview.project)[styleID] == 48)
    near(back.output.preview.project.layers[n].art!.shapes[0].strokeWidth,p.sharedStyles.first!.values.width!)
    try back.output.bytes.write(to:work.appendingPathComponent("Private-Moho-RepeatedWidth-Restored.moho"))
    print("PASS Kusi repeats 13.5→3.375 px on a reopened local override; 3 ratios and 47 linked users retained; mismatched pressure, color, original, clipping, or second slot refused")
}


// The official Kusi primary style provides width but no outline color.
// Support the documented separate color override, not a synthesized
// attachment, arbitrary animated colors, or shared-color interchange.
func isolatedMohoStrokeChecks(source:URL,project p:Project,styleID:UUID) throws {
    let bytes = try MohoExchange.readSource(source)
    let n = p.layers.firstIndex(where:{ $0.name == "nose" })!
    let layer = p.layers[n], targetColor = "#FF0000"
    let shape = layer.art!.shapes[0]
    guard shape.strokeHex == "#000000", shape.styleLinks?.width == styleID,
          let pressure = shape.ink?.stops, pressure.count == 3,
          pressure.allSatisfy({ $0.hex == shape.strokeHex }) else { fatalError("Kusi stroke override fixture drifted") }
    var q = p
    try VectorOutlineEdit.apply(layer:layer.id,shape:0,colorHex:targetColor,strokeWidth:nil,in:&q)
    var wanted = shape
    wanted.strokeHex = targetColor
    for i in pressure.indices { wanted.ink!.stops[i].hex = targetColor }
    check(q.layers[n].art?.shapes[0] == wanted && q.layers[n].bounds == layer.bounds
          && q.sharedStyles == p.sharedStyles && StyleBook.counts(in:q)[styleID] == 48)
    var elsewhere = q
    elsewhere.layers[n] = p.layers[n]
    check(elsewhere == p)
    let pack = work.appendingPathComponent("Private-Moho-StrokeColor.animuse-pack")
    try ProjectPack.save(q,audioURL:nil,to:pack)
    let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
    check(reopened == q)
    let shown = try MohoOverlay.preview(reopened,original:source)
    check(shown.receipt.changedValues == 2 && shown.receipt.changes.count == 1
          && shown.receipt.changes[0].contains("继承线宽不变"))
    let path = work.appendingPathComponent("Private-Moho-StrokeColor.moho")
    try shown.output.bytes.write(to:path)
    try JSONEncoder().encode(shown.receipt).write(to:work.appendingPathComponent("Private-Moho-StrokeColor.json"))
    let read = try MohoExchange.load(path).project
    check(read.layers[n].art?.shapes[0] == wanted && read.sharedStyles == p.sharedStyles)
    let stillOriginal = try MohoExchange.readSource(source)
    check(stillOriginal == bytes)

    // A separately authored chromatic knot isn't the static base swatch.
    // Keep it in the native edit, but don't claim that it can be written
    // into the original source's uniform-color pressure path.
    var nativeKnots = p
    nativeKnots.layers[n].art!.shapes[0].ink!.stops[1].hex = "#1177BB"
    try VectorOutlineEdit.apply(layer:layer.id,shape:0,colorHex:targetColor,strokeWidth:nil,in:&nativeKnots)
    check(nativeKnots.layers[n].art?.shapes[0].ink?.stops.map(\.hex) == [targetColor,"#1177BB",targetColor])
    rejected { _ = try MohoOverlay.preview(nativeKnots,original:source) }
    var equivalent = p
    do {
        try VectorOutlineEdit.apply(layer:layer.id,shape:0,colorHex:"#000000FF",strokeWidth:nil,in:&equivalent)
        fatalError("aliased original stroke swatch triggered an override")
    } catch VectorOutlineEdit.Failure.noChange {}
    check(equivalent == p)
    var timed = q
    timed.layers[n].art!.shapes[0].ink!.stops[0].width += 0.25
    rejected { _ = try MohoOverlay.preview(timed,original:source) }

    // Color separation from the linked width must survive a subsequent
    // shared-width edit, even when both are reviewed against one original.
    var both = q
    let report = try StyleBook.apply(.update(styleID,StyleValues(width:6.75)),in:&both)
    check(report.changed == 48)
    let bothProof = try MohoOverlay.preview(both,original:source)
    check(bothProof.receipt.changedValues == 3)
    let two = bothProof.output.preview.project.layer(layer.id)!.art!.shapes[0]
    check(two.strokeHex == targetColor && two.styleLinks?.width == styleID &&
          two.ink?.stops.map(\.hex) == [targetColor,targetColor,targetColor])
    near(two.strokeWidth,6.75)
    for (old,new) in zip(pressure,two.ink!.stops) { near(old.width/shape.strokeWidth,new.width/6.75) }
    try bothProof.output.bytes.write(to:work.appendingPathComponent("Private-Moho-StrokeColor-AndWidth.moho"))
    if ProcessInfo.processInfo.environment["MOHO_PIXELS"] == "1" {
        try saveHTML(p,"Private-Moho-StrokeColorSource")
        try saveHTML(q,"Private-Moho-StrokeColorTarget")
        try saveHTML(read,"Private-Moho-StrokeColorReadback")
    }

    // A source that supplies its own inherited color, an ambiguous second
    // selector, or an animated local color is intentionally outside scope.
    typealias Raw = MohoExchange.Object
    func changeMesh(_ rows:[Raw],_ modify:(inout Raw)->Void) -> [Raw] {
        rows.map { input in
            var row = input
            if (row["uuid"] as? String).flatMap(UUID.init(uuidString:)) == layer.id, var mesh = row["mesh"] as? Raw {
                modify(&mesh); row["mesh"] = mesh
            } else if let children = row["layers"] as? [Raw] {
                row["layers"] = changeMesh(children,modify)
            }
            return row
        }
    }
    for variant in 0...2 {
        var raw = try MohoExchange.prepared(bytes).1
        if variant == 0 {
            var styles = raw["styles"] as! [Raw]
            styles[0]["define_line_col"] = true
            raw["styles"] = styles
        } else {
            raw["layers"] = changeMesh(raw["layers"] as! [Raw]) { mesh in
                var shapes = mesh["shapes"] as! [Raw]
                if variant == 1 { shapes[0]["inherited_style2_name"] = "Unverified second style" }
                else {
                    var style = shapes[0]["style"] as! Raw
                    var channel = style["line_color"] as! Raw
                    let values = channel["val"] as! [Raw], modes = channel["interp"] as! [Raw]
                    channel["when"] = [0,1]; channel["val"] = values + values; channel["interp"] = modes + modes
                    style["line_color"] = channel; shapes[0]["style"] = style
                }
                mesh["shapes"] = shapes
            }
        }
        let altered = work.appendingPathComponent("Private-Moho-StrokeColor-Refused-\(variant).moho")
        try MohoExchange.archive(JSONSerialization.data(withJSONObject:raw)).write(to:altered)
        var bad = try MohoExchange.load(altered).project
        try VectorOutlineEdit.apply(layer:layer.id,shape:0,colorHex:targetColor,strokeWidth:nil,in:&bad)
        rejected { _ = try MohoOverlay.preview(bad,original:altered) }
    }
    print("PASS Kusi stroke override: black→red; active shared width and 3 pressure widths retained; source color owner, second selector and color tracks rejected")
}


// Actual default-false swatches from two official v1041 course drawings:
// Kusi has a width-only UUID; Cans has no applied style on this shape.
func localSolidMohoFillChecks(source:URL,cans:URL) throws {
    let before = try MohoExchange.readSource(source)
    let p = try MohoExchange.load(source).project
    let n = p.layers.firstIndex(where:{ $0.name == "nose" })!
    let target = p.layers[n].id
    let sh = p.layers[n].art!.shapes[0]
    guard let widthID = sh.styleLinks?.width, sh.ink?.stops.count == 3,
          sh.fillHex == "#A56957", VectorSolidFillEdit.eligible(sh),
          StyleBook.counts(in:p)[widthID] == 48 else { fatalError("Kusi fill fixture drifted") }
    let fill = "#A56900"
    var q = p
    try VectorSolidFillEdit.apply(layer:target,shape:0,colorHex:fill,in:&q)
    var wanted = sh
    wanted.fillHex = fill
    check(q.layers[n].art?.shapes[0] == wanted && q.layers[n].bounds == p.layers[n].bounds
          && q.sharedStyles == p.sharedStyles && StyleBook.counts(in:q)[widthID] == 48)
    var elsewhere = q
    elsewhere.layers[n] = p.layers[n]
    check(elsewhere == p)
    let saved = work.appendingPathComponent("Private-Moho-SolidFill.animuse-pack")
    try ProjectPack.save(q,audioURL:nil,to:saved)
    let stored = try ProjectPack.load(Data(contentsOf:saved)).0
    check(stored == q)
    let overlay = try MohoOverlay.preview(stored,original:source)
    check(overlay.receipt.changedValues == 2 && overlay.receipt.changes.count == 1
          && overlay.receipt.changes[0].contains("本地静态填色"))
    let copy = work.appendingPathComponent("Private-Moho-SolidFill.moho")
    try overlay.output.bytes.write(to:copy)
    try JSONEncoder().encode(overlay.receipt).write(to:work.appendingPathComponent("Private-Moho-SolidFill.json"))
    let read = try MohoExchange.load(copy).project
    check(read.layers[n].art?.shapes[0] == wanted && read.sharedStyles == p.sharedStyles)
    let unchanged = try MohoExchange.readSource(source)
    check(unchanged == before)
    if ProcessInfo.processInfo.environment["MOHO_PIXELS"] == "1" {
        try saveHTML(p,"Private-Moho-SolidFillSource")
        try saveHTML(q,"Private-Moho-SolidFillTarget")
        try saveHTML(read,"Private-Moho-SolidFillReadback")
    }

    var twice = read
    try VectorSolidFillEdit.apply(layer:target,shape:0,colorHex:"#A569FF",in:&twice)
    let repeated = try MohoOverlay.preview(twice,original:copy)
    check(repeated.receipt.changedValues == 1)
    try repeated.output.bytes.write(to:work.appendingPathComponent("Private-Moho-SolidFill-Reedit.moho"))

    var both = q
    let report = try StyleBook.apply(.update(widthID,StyleValues(width:6.75)),in:&both)
    check(report.changed == 48)
    let bothProof = try MohoOverlay.preview(both,original:source)
    check(bothProof.receipt.changedValues == 3)
    let combined = bothProof.output.preview.project.layer(target)!.art!.shapes[0]
    check(combined.fillHex == fill && combined.strokeHex == sh.strokeHex &&
          combined.styleLinks?.width == widthID && combined.ink?.stops.count == 3)
    near(combined.strokeWidth,6.75)
    try bothProof.output.bytes.write(to:work.appendingPathComponent("Private-Moho-SolidFill-AndWidth.moho"))

    var plain = try MohoExchange.load(cans).project
    let can = plain.layers.first(where:{ $0.name == "can6" })!
    check(can.art?.shapes.first?.fillHex == "#E65656" && can.art?.shapes.first?.styleLinks == nil)
    try VectorSolidFillEdit.apply(layer:can.id,shape:0,colorHex:"#005656",in:&plain)
    let plainProof = try MohoOverlay.preview(plain,original:cans)
    check(plainProof.receipt.changedValues == 2)
    try plainProof.output.bytes.write(to:work.appendingPathComponent("Private-Moho-Cans-SolidFill.moho"))

    for invalid in ["#A56957FF","#FFFFFF00"] {
        var frozen = p
        rejected { try VectorSolidFillEdit.apply(layer:target,shape:0,colorHex:invalid,in:&frozen) }
        check(frozen == p)
    }
    var ramp = p
    ramp.layers[n].art!.shapes[0].gradient = MohoReader.uniformPaint(sh.fillHex)
    let rampStart = ramp
    rejected { try VectorSolidFillEdit.apply(layer:target,shape:0,colorHex:fill,in:&ramp) }
    check(ramp == rampStart)
    var displaced = q
    displaced.layers[n].art!.shapes[0].ink!.stops[0].width += 0.2
    rejected { _ = try MohoOverlay.preview(displaced,original:source) }

    typealias Raw = MohoExchange.Object
    func editLayer(_ rows:[Raw],_ modify:(inout Raw)->Void) -> [Raw] {
        rows.map { input in
            var row = input
            if (row["uuid"] as? String).flatMap(UUID.init(uuidString:)) == target, var mesh = row["mesh"] as? Raw {
                var shapes = mesh["shapes"] as! [Raw]
                modify(&shapes[0]); mesh["shapes"] = shapes; row["mesh"] = mesh
            } else if let children = row["layers"] as? [Raw] {
                row["layers"] = editLayer(children,modify)
            }
            return row
        }
    }
    for variant in 0...5 {
        var raw = try MohoExchange.prepared(before).1
        if variant == 0 {
            var styles = raw["styles"] as! [Raw]
            styles[0]["define_fill_color"] = true
            raw["styles"] = styles
        } else {
            raw["layers"] = editLayer(raw["layers"] as! [Raw]) { shape in
                switch variant {
                case 1: shape["inherited_style2_name"] = "Unwitnessed second style"
                case 2: shape["fill_allowed"] = false
                case 3: shape["combo_mode"] = 1
                default:
                    var style = shape["style"] as! Raw
                    if variant == 4 {
                        // Import can simplify an equal first-frame key, but it is not static native truth.
                        var paint = style["fill_color"] as! Raw
                        let values = paint["val"] as! [Raw], modes = paint["interp"] as! [Raw]
                        paint["when"] = [0,1]; paint["val"] = values + values; paint["interp"] = modes + modes
                        style["fill_color"] = paint
                    } else {
                        style["fill_effect"] = "Unwitnessed effect"
                    }
                    shape["style"] = style
                }
            }
        }
        let file = work.appendingPathComponent("Private-Moho-SolidFill-Refused-\(variant).moho")
        try MohoExchange.archive(JSONSerialization.data(withJSONObject:raw)).write(to:file)
        var invalid = try MohoExchange.load(file).project
        try VectorSolidFillEdit.apply(layer:target,shape:0,colorHex:fill,in:&invalid)
        do { _ = try MohoOverlay.preview(invalid,original:file); fatalError("unproven solid fill source variant \(variant) was written") }
        catch MohoOverlay.Failure.dependency {}
    }
    print("PASS official Kusi/Cans local fill: first override two fields, re-edit one, width batch three; invalid owners/effects/tracks/flags refused")
}

/// Official v1041 Cans has no style selector on can6. Both local pen
/// switches start OFF, even though the outline is visible and editable.
func unstyledMohoPenChecks(_ source:URL) throws {
    let bytes = try MohoExchange.readSource(source)
    let p = try MohoExchange.load(source).project
    let n = p.layers.firstIndex(where:{ $0.name == "can6" })!
    let id = p.layers[n].id, original = p.layers[n].art!.shapes[0]
    check(original.styleLinks == nil && original.ink == nil && original.strokeHex == "#463201")
    near(original.strokeWidth,0.002989*720)
    var joint:URL?
    for (label,color,width) in [("Color","#4632FF",nil as Double?),
                                ("Width",nil as String?,9.0),("Both","#4632FF",9.0)] {
        var q = p
        try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:color,strokeWidth:width,in:&q)
        var expected = original
        if let color { expected.strokeHex = color }
        if let width { expected.strokeWidth = width }
        check(q.layers[n].art?.shapes[0] == expected)
        var unchanged = q
        unchanged.layers[n] = p.layers[n]
        check(unchanged == p)
        let out = try MohoOverlay.preview(q,original:source)
        check(out.receipt.changedValues == (label == "Both" ? 4 : 2))
        let name = "Private-Moho-CanPen-"+label
        let file = work.appendingPathComponent(name+".moho")
        try out.output.bytes.write(to:file)
        try JSONEncoder().encode(out.receipt).write(to:work.appendingPathComponent(name+".json"))
        let reread = try MohoExchange.load(file).project
        check(reread.layers[n].art == q.layers[n].art && reread.layers[n].bounds == q.layers[n].bounds)
        if label == "Both" {
            joint = file
            if ProcessInfo.processInfo.environment["MOHO_PIXELS"] == "1" {
                try saveHTML(p,"Private-Moho-CanPenSource")
                try saveHTML(q,"Private-Moho-CanPenTarget")
                try saveHTML(reread,"Private-Moho-CanPenReadback")
            }
        }
    }
    var q = try MohoExchange.load(joint!).project
    try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:"#463200",strokeWidth:nil,in:&q)
    let again = try MohoOverlay.preview(q,original:joint!)
    check(again.receipt.changedValues == 1)
    try again.output.bytes.write(to:work.appendingPathComponent("Private-Moho-CanPen-Reedit.moho"))
    // Exercise the entire course illustration, including layered shapes
    // with differing source colours and a fill edit sharing the first pen.
    var mixed = p, count = 0
    for layer in p.layers {
        guard let art = layer.art else { continue }
        for (j,shape) in art.shapes.enumerated() where shape.strokeHex != nil && shape.strokeWidth > 0 {
            try VectorOutlineEdit.apply(layer:layer.id,shape:j,colorHex:"#4632FF",strokeWidth:9,in:&mixed)
            count += 1
        }
    }
    try VectorSolidFillEdit.apply(layer:id,shape:0,colorHex:"#005656",in:&mixed)
    let batch = try MohoOverlay.preview(mixed,original:source)
    check(count == 76 && batch.receipt.changedValues == 340 && batch.receipt.preservedJSONBytes == 943359)
    check(mixed.layers.allSatisfy { layer in
        guard let got = batch.output.preview.project.layer(layer.id) else { return false }
        return got.art == layer.art && got.bounds == layer.bounds
    })
    try batch.output.bytes.write(to:work.appendingPathComponent("Private-Moho-CanPen-Batch.moho"))

    let retained = try MohoExchange.readSource(source)
    check(retained == bytes)
    rejected { _ = try MohoOverlay.preview(q,original:source) }

    typealias Row = MohoExchange.Object
    for variant in 0...8 {
        var d = try MohoExchange.prepared(bytes).1
        var layers = d["layers"] as! [Row], children = layers[0]["layers"] as! [Row]
        check(children[0]["name"] as? String == "can6")
        var mesh = children[0]["mesh"] as! Row, shapes = mesh["shapes"] as! [Row]
        var style = shapes[0]["style"] as! Row, pen = style["line_color"] as! Row
        switch variant {
        case 0: shapes[0]["inherited_style2_name"] = "unknown"
        case 1: style["brush_name"] = "unwitnessed"
        case 2: shapes[0]["combo_mode"] = 2
        case 3: style["define_line_col"] = 0
        case 4: pen["mute"] = true
        case 5:
            pen["when"] = [0,1]
            let values = pen["val"] as! [Row], modes = pen["interp"] as! [Row]
            pen["val"] = values + values; pen["interp"] = modes + modes
        case 6: pen["future_effect"] = "unknown"
        case 7:
            var points = mesh["points"] as! [Row]
            points[0]["colored"] = true
            mesh["points"] = points
        default: shapes[0]["inherited_style_uuid"] = UUID().uuidString
        }
        style["line_color"] = pen; shapes[0]["style"] = style; mesh["shapes"] = shapes
        children[0]["mesh"] = mesh; layers[0]["layers"] = children; d["layers"] = layers
        let altered = work.appendingPathComponent("Private-Moho-CanPen-Refused-\(variant).moho")
        try MohoExchange.archive(JSONSerialization.data(withJSONObject:d)).write(to:altered)
        var bad = try MohoExchange.load(altered).project
        try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:"#4632FF",strokeWidth:9,in:&bad)
        do { _ = try MohoOverlay.preview(bad,original:altered); fatalError("unsafe pen variant \(variant)") }
        catch MohoOverlay.Failure.dependency {}
    }
    print("PASS Cans independent pen: 2/2/4 colour/width/both, 1-field re-edit, wrong original and 9 unsafe variants refused")
}

func combinedMohoPenChecks(_ source:URL) throws {
    func matchesArt(_ a:Project,_ b:Project) -> Bool {
        guard a.layers.count == b.layers.count else { return false }
        for i in a.layers.indices where a.layers[i].art != b.layers[i].art { return false }
        return true
    }
    let rawSource = try MohoExchange.readSource(source)
    let p = try MohoExchange.load(source).project
    let i = p.layers.firstIndex(where:{ $0.name == "nose" })!
    let id = p.layers[i].id, a = p.layers[i].art!.shapes[0], owner = a.styleLinks!.width!
    let color = "#FF000080", width = 13.5
    check(a.ink?.stops.count == 3 && StyleBook.counts(in:p)[owner] == 48)
    var edit = p
    try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:color,strokeWidth:width,in:&edit)
    let target = edit.layers[i].art!.shapes[0]
    check(target.styleLinks?.width == nil && edit.sharedStyles == p.sharedStyles &&
          target.commands == a.commands && target.fillHex == a.fillHex && target.ink?.stops.count == 3 &&
          StyleBook.counts(in:edit)[owner] == 47)
    for (old,new) in zip(a.ink!.stops,target.ink!.stops) {
        check(old.command == new.command && old.time == new.time && new.hex == color)
        near(old.width/a.strokeWidth,new.width/target.strokeWidth)
    }
    var unselected = edit
    unselected.layers[i] = p.layers[i]; check(unselected == p)
    let copy = work.appendingPathComponent("Private-Moho-CombinedPen.moho")
    let result = try MohoOverlay.preview(edit,original:source)
    check(result.receipt.changedValues == 5)
    try result.output.bytes.write(to:copy)
    try JSONEncoder().encode(result.receipt).write(to:copy.deletingPathExtension().appendingPathExtension("json"))
    let reread = try MohoExchange.load(copy).project
    check(reread.sharedStyles == p.sharedStyles && matchesArt(reread,edit))
    if ProcessInfo.processInfo.environment["MOHO_PIXELS"] == "1" {
        try saveHTML(p,"Private-Moho-CombinedPenSource")
        try saveHTML(edit,"Private-Moho-CombinedPenTarget")
        try saveHTML(reread,"Private-Moho-CombinedPenReadback")
    }

    for widthFirst in [false,true] {
        var q = p
        if widthFirst {
            try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:nil,strokeWidth:width,in:&q)
            try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:color,strokeWidth:nil,preservingPressureRatio:true,in:&q)
        } else {
            try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:color,strokeWidth:nil,in:&q)
            try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:nil,strokeWidth:width,in:&q)
        }
        check(q == edit,"order-independent reviewed pressure edits")
        let out = try MohoOverlay.preview(q,original:source)
        let outJSON = try MohoExchange.prepared(out.output.bytes).0
        let expectedJSON = try MohoExchange.prepared(result.output.bytes).0
        check(outJSON == expectedJSON,"order-independent raw source copy")
    }

    // Re-open the desktop-readable copy, then make a narrower and more
    // opaque pen from its still-editable original pressure points.
    var q = reread
    try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:"#FF0000E0",strokeWidth:3.375,
                                preservingPressureRatio:true,in:&q)
    let repeated = try MohoOverlay.preview(q,original:copy)
    check(repeated.receipt.changedValues == 2 && matchesArt(repeated.output.preview.project,q))
    try repeated.output.bytes.write(to:work.appendingPathComponent("Private-Moho-CombinedPen-Reedit.moho"))

    // An independent contour shares the same library width, not the same
    // pressure sequence or fill. Do not repaint another use of the width.
    var multiple = edit
    let hand = p.layers.first(where:{ $0.name == "hand 2" })!, handSource = hand.art!.shapes[5]
    check(handSource.styleLinks?.width == owner && handSource.ink?.stops.isEmpty == false)
    try VectorOutlineEdit.apply(layer:hand.id,shape:5,colorHex:"#0000FF",strokeWidth:6.75,in:&multiple)
    try VectorSolidFillEdit.apply(layer:id,shape:0,colorHex:"#A56900",in:&multiple)
    let mixed = try MohoOverlay.preview(multiple,original:source)
    check(mixed.receipt.changedValues == 11 && matchesArt(mixed.output.preview.project,multiple))
    check(multiple.layer(hand.id)?.art?.shapes[6] == hand.art?.shapes[6])
    try mixed.output.bytes.write(to:work.appendingPathComponent("Private-Moho-CombinedPen-HandFill.moho"))
    let sourceAgain = try MohoExchange.readSource(source)
    check(sourceAgain == rawSource)
    rejected { _ = try MohoOverlay.preview(reread,original:source) }

    // Ordinary edits may deliberately author individual colors or absolute
    // ink widths. Do not pretend those are a uniform source pen.
    var wrong = edit
    wrong.layers[i].art!.shapes[0].ink!.stops[0].hex = "#112233"
    rejected { _ = try MohoOverlay.preview(wrong,original:source) }
    wrong = edit
    wrong.layers[i].art!.shapes[0].ink!.stops[0].width += 0.5
    rejected { _ = try MohoOverlay.preview(wrong,original:source) }
    var absolute = reread
    try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:"#FF0000E0",strokeWidth:3.375,in:&absolute)
    rejected { _ = try MohoOverlay.preview(absolute,original:copy) }

    // Real source with adversarial schema/data mutations, not merely a
    // local String substitution. None may produce a desktop archive.
    typealias Row = MohoExchange.Object
    for variant in 0...5 {
        var doc = try MohoExchange.prepared(rawSource).1
        var root = doc["layers"] as! [Row], rig = root[0]["layers"] as! [Row],
            head = rig[6]["layers"] as! [Row], mesh = head[2]["mesh"] as! Row,
            shapes = mesh["shapes"] as! [Row], points = mesh["points"] as! [Row]
        var style = shapes[0]["style"] as! Row, line = style["line_color"] as! Row,
            pressure = points[0]["width"] as! Row
        switch variant {
        case 0: points[0]["colored"] = true
        case 1: pressure["future_interpolation"] = "unsupported"
        case 2:
            pressure["when"] = [0,5]
            pressure["val"] = [0.9,0.9]
            let config = pressure["interp"] as! [Row]
            pressure["interp"] = config + config
        case 3: line["future_effect"] = true
        case 4: shapes[0]["inherited_style2_name"] = "unproved"
        default:
            var library = doc["styles"] as! [Row]
            library[0]["define_line_col"] = true
            doc["styles"] = library
        }
        style["line_color"] = line; shapes[0]["style"] = style; mesh["shapes"] = shapes
        points[0]["width"] = pressure; mesh["points"] = points
        head[2]["mesh"] = mesh; rig[6]["layers"] = head; root[0]["layers"] = rig; doc["layers"] = root
        let unsafe = work.appendingPathComponent("Private-Moho-CombinedPen-Refused-\(variant).moho")
        try MohoExchange.archive(JSONSerialization.data(withJSONObject:doc)).write(to:unsafe)
        var bad = try MohoExchange.load(unsafe).project
        try VectorOutlineEdit.apply(layer:id,shape:0,colorHex:color,strokeWidth:width,preservingPressureRatio:true,in:&bad)
        rejected({ _ = try MohoOverlay.preview(bad,original:unsafe) })
    }
    print("PASS Kusi raw pressure pens: exact width + RGBA, order invariance, local re-edit, independent hand + fill and refusal tests")
}

func mohoStrokeExposureChecks(_ course:URL) throws {
    for (label,name,index) in [("Kusi","hand 2",5),("Cans","can6",10)] {
        let source = course.appendingPathComponent(label+".moho")
        let sourceBytes = try MohoExchange.readSource(source)
        let p = try MohoExchange.load(source).project
        let i = p.layers.firstIndex(where:{ $0.name == name })!
        let id = p.layers[i].id, clock = p.frameClock
        let old = p.layers[i].art!.shapes[index], oldProfile = old.ink ?? InkProfile()
        check(oldProfile.keys.isEmpty && old.strokeWidth > 0)
        var q = p
        let movingHead = label == "Kusi"
        try q.layers[i].setInkKey(shape:index,time:0,end:0)
        try q.layers[i].setInkKey(shape:index,time:1,start:movingHead ? 0.15 : 0,end:0.6)
        try q.layers[i].setInkKey(shape:index,time:2,start:movingHead ? 0.35 : 0,end:1)
        let expected = q.layers[i].art!.shapes[index].ink!
        let patch = try MohoOverlay.preview(q,original:source)
        let output = work.appendingPathComponent("Private-Moho-Exposure-"+label+".moho")
        check(patch.receipt.changedValues == (movingHead ? 6 : 3) && patch.receipt.sampledFrames == 240)
        check(patch.receipt.originalJSONBytes == patch.receipt.preservedJSONBytes)
        try patch.output.bytes.write(to:output)
        try JSONEncoder().encode(patch.receipt).write(to:output.deletingPathExtension().appendingPathExtension("json"))
        let reread = try MohoExchange.load(output).project
        let recovered = reread.layers[i].art!.shapes[index].ink!
        check(recovered == expected && oldProfile.stops == recovered.stops)
        check(p.layers.allSatisfy { layer in
            guard var new = reread.layer(layer.id)?.art else { return layer.art == nil }
            if layer.id == id { new.shapes[index] = old }
            return new == layer.art
        },"All other art unchanged on reread")
        for n in 0..<240 {
            let t = clock.seconds(n), state = recovered.sample(at:t)
            let t0 = min(1,t), t1 = min(1,max(0,t-1))
            near(state.start,movingHead ? 0.15*t0 + 0.2*t1 : 0)
            near(state.end,0.6*t0 + 0.4*t1)
            near(state.widthScale,1)
        }
        let retained = try MohoExchange.readSource(source)
        check(retained == sourceBytes)

        if movingHead {
            if ProcessInfo.processInfo.environment["MOHO_PIXELS"] == "1" {
                try saveHTML(p,"Private-Moho-ExposureSource")
                try saveHTML(q,"Private-Moho-ExposureTarget")
                try saveHTML(reread,"Private-Moho-ExposureReadback")
            }
            var reEdit = reread
            try reEdit.layers[i].setInkKey(shape:index,time:1,start:0.15,end:0.75)
            let edited = try MohoOverlay.preview(reEdit,original:output)
            check(edited.receipt.changedValues == 1)
            near(edited.output.preview.project.layers[i].art!.shapes[index].ink!.sample(at:1).end,0.75)
            try edited.output.bytes.write(to:work.appendingPathComponent("Private-Moho-Exposure-Reedit.moho"))

            for variant in 0...3 {
                var fail = q
                switch variant {
                case 0: try fail.layers[i].setInkKey(shape:index,time:1,start:0.15,end:0.6,flow:.reverse)
                case 1: try fail.layers[i].setInkKey(shape:index,time:1,start:0.15,end:0.6,widthScale:2)
                case 2: try fail.layers[i].setInkKey(shape:index,time:0.015,start:0,end:0.1)
                default: try fail.layers[i].removeInkKey(shape:index,time:0)
                }
                rejected { _ = try MohoOverlay.preview(fail,original:source) }
            }

            typealias Row = MohoExchange.Object
            for variant in 0...4 {
                var raw = try MohoExchange.prepared(sourceBytes).1
                var top = raw["layers"] as! [Row], rig = top[0]["layers"] as! [Row], mesh = rig[2]["mesh"] as! Row
                var curves = mesh["curves"] as! [Row], shapes = mesh["shapes"] as! [Row]
                var end = curves[2]["end_percent"] as! Row
                switch variant {
                case 0: shapes[6]["edges"] = shapes[5]["edges"]
                case 1: end["mute"] = true
                case 2: end["unsupported_interpolation"] = 1
                case 3: curves[2]["profile_curve_id"] = 5
                default:
                    end["when"] = [0,1,25]; end["val"] = [1.1,0.4,1]
                    var bad = (end["interp"] as! [Row])[0]; bad["im"] = 2
                    end["interp"] = [bad,bad,bad]
                }
                curves[2]["end_percent"] = end; mesh["curves"] = curves; mesh["shapes"] = shapes
                rig[2]["mesh"] = mesh; top[0]["layers"] = rig; raw["layers"] = top
                let wrong = work.appendingPathComponent("Private-Moho-Exposure-Refused-\(variant).moho")
                try MohoExchange.archive(JSONSerialization.data(withJSONObject:raw)).write(to:wrong)
                var invalid = try MohoExchange.load(wrong).project
                let slot = invalid.layerIndex(id)!
                try invalid.layers[slot].setInkKey(shape:index,time:0,end:0)
                try invalid.layers[slot].setInkKey(shape:index,time:1,end:0.6)
                try invalid.layers[slot].setInkKey(shape:index,time:2,end:1)
                rejected { _ = try MohoOverlay.preview(invalid,original:wrong) }
            }
        }
    }
    print("PASS native stroke exposure: 480 original course frames, both or one endpoint, preserve raw setup and pressure, sparse re-edit, 9 refusals")
}

func mohoVisibilityChecks(_ course:URL) throws {
    for (label,name,first,last) in [("Kusi","hand 2",24,36),("Cans","can6",12,24)] {
        let source = course.appendingPathComponent(label+".moho")
        let sourceBytes = try MohoExchange.readSource(source)
        let p = try MohoExchange.load(source).project
        let i = p.layers.firstIndex(where:{ $0.name == name })!
        let layer = p.layers[i], clock = p.frameClock
        check(layer.timelineBlock == nil && layer.visible,"Ordinary native static true creates no dummy gate")
        let neutral = try MohoOverlay.preview(p,original:source)
        check(neutral.receipt.changedValues == 0 && neutral.receipt.originalJSONBytes == neutral.receipt.preservedJSONBytes)
        var q = p
        try LayerSequencer.apply(.hide,layer:layer.id,frame:first,in:&q)
        try LayerSequencer.apply(.show,layer:layer.id,frame:last,in:&q)
        let file = work.appendingPathComponent("Private-Moho-Visibility-"+label+".moho")
        let result = try MohoOverlay.preview(q,original:source)
        check(result.receipt.changedValues == 4 && result.receipt.sampledFrames == 240)
        check(result.receipt.originalJSONBytes-result.receipt.preservedJSONBytes == 5,"Only original activation bool was replaced")
        try result.output.bytes.write(to:file)
        try JSONEncoder().encode(result.receipt).write(to:file.deletingPathExtension().appendingPathExtension("json"))
        let reread = try MohoExchange.load(file).project
        check(reread.layers[i].timelineBlock == q.layers[i].timelineBlock && reread.layers[i].visible == layer.visible)
        check(reread.layers[i].art == layer.art && reread.layers[i].anim.opacity == layer.anim.opacity)
        for frame in 0..<240 {
            let ticks = [clock.seconds(frame),clock.seconds(frame)+0.5/clock.rate]
            for t in ticks {
                check(reread.layers[i].timelineBlock?.shown(at:t) == (frame < first || frame >= last))
                near(reread.layers[i].anim.opacity.value(at:t),1)
            }
        }
        let fresh = try MohoExchange.readSource(source)
        check(fresh == sourceBytes)

        if label == "Kusi" {
            if ProcessInfo.processInfo.environment["MOHO_PIXELS"] == "1" {
                try saveHTML(p,"Private-Moho-VisibilitySource")
                try saveHTML(q,"Private-Moho-VisibilityTarget")
                try saveHTML(reread,"Private-Moho-VisibilityReadback")
            }
            var revise = reread
            try LayerSequencer.apply(.show,layer:layer.id,frame:first,in:&revise)
            let rerevised = try MohoOverlay.preview(revise,original:file)
            check(rerevised.receipt.changedValues == 1)
            try rerevised.output.bytes.write(to:work.appendingPathComponent("Private-Moho-Visibility-Reedit.moho"))
            var clear = reread
            try LayerSequencer.apply(.remove,layer:layer.id,frame:first,in:&clear)
            try LayerSequencer.apply(.remove,layer:layer.id,frame:last,in:&clear)
            let cleared = try MohoOverlay.preview(clear,original:file)
            check(cleared.receipt.changedValues == 3 && cleared.output.preview.project.layers[i].timelineBlock == nil)
            try cleared.output.bytes.write(to:work.appendingPathComponent("Private-Moho-Visibility-Clear.moho"))
            var continuous = p
            continuous.layers[i].anim.opacity = Track(defaultValue:0.75)
            let opacityOnly = try MohoOverlay.preview(continuous,original:source)
            check(opacityOnly.receipt.changedValues == 4 && opacityOnly.output.preview.project.layers[i].timelineBlock == nil)
            near(opacityOnly.output.preview.project.layers[i].anim.opacity.value(at:0.66),0.75)

            // Exercise non-1 source start, an originally hidden setup,
            // continuous opacity and a separate, closed saved eye.
            typealias Row = MohoExchange.Object
            let doc = try MohoExchange.prepared(sourceBytes).1
            func variant(_ update:(inout Row,inout Row,inout Row)->Void) throws ->Data {
                var raw = doc, top = raw["layers"] as! [Row], rig = top[0]["layers"] as! [Row]
                var target = rig[2], effects = target["layer_effects"] as! Row
                var settings = raw["project_data"] as! Row
                update(&target,&effects,&settings)
                target["layer_effects"] = effects; rig[2] = target; top[0]["layers"] = rig
                raw["layers"] = top; raw["project_data"] = settings
                return try MohoExchange.archive(JSONSerialization.data(withJSONObject:raw))
            }
            let derived = work.appendingPathComponent("Private-Moho-Visibility-Active.moho")
            let active = try variant { row,effects,settings in
                settings["start_frame"] = 7
                row["visible"] = false
                row["animated_layer_effects"] = true
                var gate = effects["visibility"] as! Row, alpha = effects["alpha"] as! Row
                let mode = (gate["interp"] as! [Row])[0]
                gate["when"] = [0,7,25,49]; gate["val"] = [false,true,false,true]; gate["interp"] = [mode,mode,mode,mode]
                alpha["when"] = [0,7,31,55]; alpha["val"] = [0.8,0.4,0.9,0.3]; alpha["interp"] = [mode,mode,mode,mode]
                effects["visibility"] = gate; effects["alpha"] = alpha
            }
            try active.write(to:derived)
            var activeProject = try MohoExchange.load(derived).project
            let untouched = activeProject.layers[i]
            check(untouched.visible == false && untouched.timelineBlock?.gates.map(\.time) == [0,0.75,1.75])
            near(untouched.anim.opacity.value(at:1),0.9)
            check(untouched.timelineBlock?.shown(at:1) == false)
            try LayerSequencer.apply(.show,layer:layer.id,frame:18,in:&activeProject)
            let activeResult = try MohoOverlay.preview(activeProject,original:derived)
            check(activeResult.receipt.changedValues == 1 && activeResult.output.preview.project.layers[i].visible == false)
            for f in 0..<234 {
                let t = clock.seconds(f)
                near(activeResult.output.preview.project.layers[i].anim.opacity.value(at:t),untouched.anim.opacity.value(at:t))
            }
            try activeResult.output.bytes.write(to:work.appendingPathComponent("Private-Moho-Visibility-ActiveEdited.moho"))

            for n in 0...5 {
                let malformed = try variant { row,effects,settings in
                    var gate = effects["visibility"] as! Row
                    switch n {
                    case 0:
                        var alpha = effects["alpha"] as! Row
                        alpha["val"] = [0.5]; effects["alpha"] = alpha
                    case 1: effects["unknown_effect"] = true
                    case 2: gate["mute"] = true
                    case 3: gate["original_action_branch"] = "unknown"
                    case 4: row["timing_offset"] = 1
                    default: row["masking"] = 1
                    }
                    effects["visibility"] = gate
                }
                let altered = work.appendingPathComponent("Private-Moho-Visibility-Refused-\(n).moho")
                try malformed.write(to:altered)
                var bad = try MohoExchange.load(altered).project
                try LayerSequencer.apply(.hide,layer:layer.id,frame:first,in:&bad)
                rejected { _ = try MohoOverlay.preview(bad,original:altered) }
            }
        }
    }
    print("PASS visibility: 960 whole/half-frame app states, one-token edit, clear, exact source frame 7, separate animated alpha, six refusals")
}

func mohoFillAnimationChecks(_ root:URL) throws {
    let authored = [(24,"#2271AC80"),(48,"#E3571900"),(72,"#59A180")]
    for (file,name) in [("Kusi","nose"),("Cans","can6")] {
        let original = root.appendingPathComponent(file+".moho")
        let untouched = try Data(contentsOf:original)
        let base = try MohoExchange.load(original).project
        let layer = base.layers.first(where:{ $0.name == name })!
        let old = layer.art!.shapes[0]
        var target = base
        for (slot,color) in authored { try VectorSolidFillEdit.applyKey(layer:layer.id,shape:0,frame:slot,colorHex:color,in:&target) }
        let proof = try MohoOverlay.preview(target,original:original)
        check(proof.receipt.changedValues == 4 && proof.receipt.sampledFrames == 240)
        check(proof.receipt.preservedJSONBytes == proof.receipt.originalJSONBytes-5)
        let reopened = proof.output.preview.project
        check(reopened.layer(layer.id)?.art == target.layer(layer.id)?.art)
        let put = reopened.layer(layer.id)!.art!.shapes[0]
        var otherChannels = put; otherChannels.paintStyle = nil; otherChannels.gradient = nil
        check(otherChannels == old,"pen, pressure, fill setup and original path unchanged")
        // Moho bone/editor IDs are regenerated on fresh import. Compare
        // authored draft equality and native re-opened geometry instead.
        check(target.layers.filter { $0.id != layer.id } == base.layers.filter { $0.id != layer.id })
        check(target.bones == base.bones && target.sharedStyles == base.sharedStyles)
        check(reopened.bones.map(\.name) == base.bones.map(\.name))
        check(reopened.sharedStyles.map(\.values) == base.sharedStyles.map(\.values))
        let track = put.paintStyle!
        check(track.base.fromHex == old.fillHex && track.keys.first?.gradient.fromHex == old.fillHex)
        for (slot,color) in authored {
            check(track.keys.first(where:{ $0.time == base.frameClock.seconds(slot) })?.gradient.fromHex == color)
        }
        check(HexColor.parse(track.sample(at:base.frameClock.seconds(36)).fromHex).a > 0 &&
              HexColor.parse(track.sample(at:base.frameClock.seconds(36)).fromHex).a < 128.0/255)
        if let clock = base.frameClock.count(seconds:base.duration) {
            for frame in 0..<clock {
                let t = base.frameClock.seconds(frame)
                check(track.sample(at:t) == target.layer(layer.id)?.art?.shapes[0].paintStyle?.sample(at:t))
            }
        }
        let saved = work.appendingPathComponent("Private-Moho-FillKeys-(file).moho")
        try proof.output.bytes.write(to:saved)
        var edit = try MohoExchange.load(saved).project
        try VectorSolidFillEdit.applyKey(layer:layer.id,shape:0,frame:24,colorHex:"#2271AD80",in:&edit)
        try VectorSolidFillEdit.applyKey(layer:layer.id,shape:0,frame:60,colorHex:"#CC440040",in:&edit)
        let repeated = try MohoOverlay.preview(edit,original:saved)
        check(repeated.receipt.changedValues == 4 && repeated.output.preview.project.layer(layer.id)?.art == edit.layer(layer.id)?.art)
        try repeated.output.bytes.write(to:work.appendingPathComponent("Private-Moho-FillKeys-(file)-Repeated.moho"))
        let sourceBytes = try Data(contentsOf:original)
        check(sourceBytes == untouched)
        for (slot,color) in [(0,"#2271AC80"),(240,"#2271AC80"),(24,"#2271AC80"),(60,"#FF000C0")] {
            var invalid = target
            check((try? VectorSolidFillEdit.applyKey(layer:layer.id,shape:0,frame:slot,colorHex:color,in:&invalid)) == nil && invalid == target)
        }
        if file == "Cans" {
            typealias Row = [String:Any]
            let source = try MohoExchange.prepared(untouched).1
            func modified(_ row:(inout Row,inout Row,inout Row,inout Row)->Void) throws -> URL {
                var doc = source, settings = doc["project_data"] as! Row
                var roots = doc["layers"] as! [Row], children = roots[0]["layers"] as! [Row]
                var mesh = children[0]["mesh"] as! Row, shapes = mesh["shapes"] as! [Row]
                var shape = shapes[0], style = shape["style"] as! Row, fill = style["fill_color"] as! Row
                row(&settings,&shape,&style,&fill)
                style["fill_color"] = fill; shape["style"] = style
                shapes[0] = shape; mesh["shapes"] = shapes; children[0]["mesh"] = mesh
                roots[0]["layers"] = children; doc["layers"] = roots; doc["project_data"] = settings
                let url = work.appendingPathComponent(UUID().uuidString+".mohoproj")
                try JSONSerialization.data(withJSONObject:doc).write(to:url)
                return url
            }
            let custom = try modified { settings,_,_,_ in settings["start_frame"] = 7 }
            defer { try? FileManager.default.removeItem(at:custom) }
            var q = try MohoExchange.load(custom).project
            try VectorSolidFillEdit.applyKey(layer:layer.id,shape:0,frame:24,colorHex:"#2271AC80",in:&q)
            let shifted = try MohoOverlay.preview(q,original:custom)
            let result = try MohoExchange.prepared(shifted.output.bytes).1
            let rootRow = (result["layers"] as! [Row])[0]
            let can = (rootRow["layers"] as! [Row])[0], mesh = can["mesh"] as! Row
            let style = (mesh["shapes"] as! [Row])[0]["style"] as! Row
            check((style["fill_color"] as! Row)["when"] as? [Int] == [0,7,31])
            check(shifted.output.preview.project.layer(layer.id)?.art == q.layer(layer.id)?.art)
            for corrupt:(inout Row,inout Row,inout Row,inout Row)->Void in [
                { _,_,_,fill in fill["ref"] = true },
                { _,_,_,fill in fill["mute"] = true },
                { _,_,_,fill in fill["future_branch"] = "Unknown" },
                { _,_,_,fill in
                    var mode = fill["interp"] as! [Row]; mode[0]["h"] = 3; fill["interp"] = mode
                },
                { _,shape,_,_ in shape["fill_allowed"] = false },
                { _,_,style,_ in style["effect_two"] = ["type":"Unknown"] },
                { _,shape,_,_ in shape["inherited_style2_name"] = "Unresolved secondary style" },
            ] {
                let raw = try modified(corrupt)
                defer { try? FileManager.default.removeItem(at:raw) }
                var draft = try MohoExchange.load(raw).project
                try VectorSolidFillEdit.applyKey(layer:layer.id,shape:0,frame:24,colorHex:"#2271AC80",in:&draft)
                check((try? MohoOverlay.preview(draft,original:raw)) == nil,"unproven channel or owner refused")
            }
        }
    }
    print("PASS official Kusi/Cans animated local RGBA: setup/color keys/ranges preserve source; 480 timeline probes and seven malformed or linked channels refused")
}

func mohoInkEdgeChecks(_ root:URL) throws {
    for (mode,name,shape,command,hidden) in [("Kusi","nose",0,3,false),("Cans","can6",0,1,true),
                                            ("Closing","body legs",5,7,true)] {
        let original = root.appendingPathComponent(mode == "Cans" ? "Cans.moho" : "Kusi.moho")
        let source = try MohoExchange.readSource(original)
        let base = try MohoExchange.load(original).project
        let i = base.layers.firstIndex(where:{ $0.name == name })!
        let ink = base.layers[i].art!.shapes[shape]
        if mode == "Closing" { check(ink.commands[command] == .close) }
        check((ink.ink?.hiddenEdges.contains(command) ?? false) != hidden)
        let neutral = try MohoOverlay.preview(base,original:original)
        let neutralJSON = try MohoExchange.prepared(neutral.output.bytes).0
        let sourceJSON = try MohoExchange.prepared(source).0
        check(neutralJSON == sourceJSON)
        var draft = base
        try draft.layers[i].setInkEdge(shape:shape,command:command,hidden:hidden)
        let proof = try MohoOverlay.preview(draft,original:original)
        check(proof.receipt.changedValues == 1)
        check(proof.receipt.preservedJSONBytes == proof.receipt.originalJSONBytes - (hidden ? 4 : 5))
        let read = proof.output.preview.project
        check(read.layers[i].art == draft.layers[i].art)
        var unaffected = read.layers[i].art!.shapes[shape]
        unaffected.ink = ink.ink
        check(unaffected == ink,"hidden edge edit must leave pressure, base fill and original commands")
        let saved = work.appendingPathComponent("Private-Moho-Edge-"+mode+".moho")
        try proof.output.bytes.write(to:saved)
        var repair = try MohoExchange.load(saved).project
        try repair.layers[i].setInkEdge(shape:shape,command:command,hidden:!hidden)
        let restored = try MohoOverlay.preview(repair,original:saved)
        let restoredJSON = try MohoExchange.prepared(restored.output.bytes).0
        check(restoredJSON == sourceJSON && restored.receipt.changedValues == 1)
        try restored.output.bytes.write(to:work.appendingPathComponent("Private-Moho-Edge-"+mode+"-Restored.moho"))
        let untouched = try MohoExchange.readSource(original)
        check(untouched == source,"original never modified")
        if mode == "Kusi" {
            // Another official contour borrows the hidden source segment
            // in shape zero of hand 2. Do not unhide both by accident.
            let h = base.layers.firstIndex(where:{ $0.name == "hand 2" })!
            let ref = base.layers[h].art!.shapes[0].ink!.hiddenEdges[0]
            var shared = base
            try shared.layers[h].setInkEdge(shape:0,command:ref,hidden:false)
            check((try? MohoOverlay.preview(shared,original:original)) == nil,"same native edge painted twice")
            let last = ink.commands.count-1
            check(ink.commands[last] == .close && ink.commands[last-1].endPoint == ink.commands[0].endPoint)
            var seam = base; try seam.layers[i].setInkEdge(shape:shape,command:last,hidden:true)
            check((try? MohoOverlay.preview(seam,original:original)) == nil,"closing cubic marker has no second painted segment")
            if ProcessInfo.processInfo.environment["MOHO_PIXELS"] == "1" {
                var dry = base; dry.layers[i].art!.shapes[shape].strokeHex = nil; dry.layers[i].art!.shapes[shape].ink = nil
                var wet = draft; wet.layers[i].art!.shapes[shape].strokeHex = nil; wet.layers[i].art!.shapes[shape].ink = nil
                for (tag,p) in [("Source",base),("Target",draft),("Readback",read),("FillSource",dry),("FillTarget",wet)] {
                    let html = HTMExport.encode(project:p,audio:nil,options:.init(fps:p.fps))
                    try Data(html.utf8).write(to:work.appendingPathComponent("Private-Moho-Edge-"+tag+".html"))
                }
            }
        }
    }
    print("PASS Moho hidden edge scope: actual ordinary line, cubic and straight close, their inverse patches, shared/empty edge refusals")
}

func mohoSmartPositionChecks(_ root:URL) throws {
    let original = root.appendingPathComponent("combi.moho")
    let bytes = try MohoExchange.readSource(original), json = try MohoExchange.prepared(bytes).0
    let base = try MohoExchange.load(original).project
    let i = base.bones.firstIndex(where:{ $0.name == "B2" })!, d = base.bones.firstIndex(where:{ $0.name == "Rotation" })!
    let driver = base.bones[d], target = base.bones[i]
    func stop(_ p:Project,_ prop:SmartProperty,_ index:Int) -> SmartChannelStop {
        p.bones[i].smartChannels!.first { $0.driver == p.bones[d].id && $0.property == prop }!.stops[index]
    }
    let x = stop(base,.boneX,0), y = stop(base,.boneY,1)
    check(x.angle < 0 && y.angle > 0 && x.angle != y.angle)
    var draft = base
    try draft.setSmartChannel(target:target.id,driver:driver.id,property:.boneX,
                              angle:(x.angle*1e7).rounded()/1e7,delta:x.delta+28.8)
    try draft.setSmartChannel(target:target.id,driver:driver.id,property:.boneY,
                              angle:(y.angle*1e7).rounded()/1e7,delta:y.delta+10.8)
    let output = try MohoOverlay.preview(draft,original:original)
    check(output.receipt.changedValues == 2 && output.receipt.originalJSONBytes == 840149 &&
          output.receipt.preservedJSONBytes == 840131)
    let saved = work.appendingPathComponent("Private-Moho-SmartPosition-Changed.moho")
    try output.output.bytes.write(to:saved)
    var reread = try MohoExchange.load(saved).project
    check(stop(reread,.boneX,0).angle == x.angle && stop(reread,.boneY,1).angle == y.angle)
    check(stop(reread,.boneX,1) == stop(base,.boneX,1) && stop(reread,.boneY,0) == stop(base,.boneY,0))
    check(abs(stop(reread,.boneX,0).delta-x.delta-28.8) < 1e-8 && abs(stop(reread,.boneY,1).delta-y.delta-10.8) < 1e-8)
    check(base.bones[d] == draft.bones[d] && base.layers == draft.layers)
    try reread.setSmartChannel(target:reread.bones[i].id,driver:reread.bones[d].id,property:.boneX,angle:x.angle,delta:x.delta)
    try reread.setSmartChannel(target:reread.bones[i].id,driver:reread.bones[d].id,property:.boneY,angle:y.angle,delta:y.delta)
    let restored = try MohoOverlay.preview(reread,original:saved)
    let restoredJSON = try MohoExchange.prepared(restored.output.bytes).0
    check(restoredJSON == json)
    try restored.output.bytes.write(to:work.appendingPathComponent("Private-Moho-SmartPosition-Restored.moho"))
    for mode in ["add","delete","ease","axis"] {
        var q = base
        switch mode {
        case "add": try q.setSmartChannel(target:target.id,driver:driver.id,property:.boneX,angle:-30,delta:-2)
        case "delete": try q.removeSmartChannel(target:target.id,driver:driver.id,property:.boneX,angle:x.angle)
        case "ease": try q.setSmartChannel(target:target.id,driver:driver.id,property:.boneX,angle:x.angle,delta:280,easing:.easeInOut)
        default: try q.setSmartChannel(target:target.id,driver:driver.id,property:.boneScaleX,angle:x.angle,delta:0.1)
        }
        check((try? MohoOverlay.preview(q,original:original)) == nil,"reject unsupported source action \(mode)")
    }
    typealias Raw = [String:Any]
    for gate in ["ref","mute","clock","curve"] {
        var raw = try MohoExchange.prepared(bytes).1
        var roots = raw["layers"] as! [Raw], skeleton = roots[0]["skeleton"] as! Raw, bones = skeleton["bones"] as! [Raw]
        var position = bones[i]["anim_pos"] as! Raw, actions = position["actions"] as! [Raw], pose = actions[0]["pose"] as! Raw
        switch gate {
        case "ref","mute": pose[gate] = true
        case "clock": pose["when"] = [0,95]
        default:
            var interp = pose["interp"] as! [Raw]; interp[1]["im"] = 2; pose["interp"] = interp
        }
        actions[0]["pose"] = pose; position["actions"] = actions; bones[i]["anim_pos"] = position
        skeleton["bones"] = bones; roots[0]["skeleton"] = skeleton; raw["layers"] = roots
        let mutant = work.appendingPathComponent(UUID().uuidString+".mohoproj")
        try JSONSerialization.data(withJSONObject:raw).write(to:mutant)
        defer { try? FileManager.default.removeItem(at:mutant) }
        var q = try MohoExchange.load(mutant).project
        let t = stop(q,.boneX,0)
        try q.setSmartChannel(target:q.bones[i].id,driver:q.bones[d].id,property:.boneX,
                              angle:gate == "mute" ? x.angle : t.angle,delta:-45)
        check((try? MohoOverlay.preview(q,original:mutant)) == nil,"reject unproved native action data \(gate)")
    }
    print("PASS official combi opposite signed XY source stops, untouched complementary channel, exact inverse and eight refused mutations")
}

func mohoSparseEndpointChecks(_ root:URL) throws {
    let source = root.appendingPathComponent("Kusi.moho")
    let bytes = try MohoExchange.readSource(source)
    let original = try MohoExchange.load(source).project
    let owner = original.bones.first(where:{ $0.name == "B28" })!
    let clip = original.actionList.first(where:{ $0.name == "B28" })!
    let row = TimelineChannel.bone(owner.id,.x)
    let prior = clip.bones[owner.id]!.x, end = prior.keys[1]
    check(prior.keys.count == 2 && prior.keys[0].time == 0 && end.time == original.frameClock.seconds(95))
    var edited = original
    try edited.retouchSparseMohoAction(clip.id,row:row,at:end.time,value:end.value+21.6)
    let amended = edited.actionList.first(where:{ $0.id == clip.id })!.bones[owner.id]!
    check(amended.x.defaultValue == prior.defaultValue && amended.x.keys[1].value == end.value+21.6 &&
          abs(amended.x.keys[0].value-prior.keys[0].value-21.6/96) < 1e-8)
    check(original.bones == edited.bones && original.layers == edited.layers && amended.y == clip.bones[owner.id]!.y)
    let proof = try MohoOverlay.preview(edited,original:source)
    check(proof.receipt.changedValues == 1 && proof.receipt.originalJSONBytes == 997252 &&
          proof.receipt.preservedJSONBytes == 997244)
    let output = work.appendingPathComponent("Private-Moho-ActionEndpoint-Kusi.moho")
    try proof.output.bytes.write(to:output)
    var reopened = try MohoExchange.load(output).project
    let id = reopened.bones.first(where:{ $0.name == "B28" })!.id,
        restored = reopened.actionList.first(where:{ $0.name == "B28" })!
    let track = restored.bones[id]!.x
    for f in 0..<96 {
        let t = original.frameClock.seconds(f)
        check(abs(track.value(at:t)-amended.x.value(at:t)) < 1e-8 &&
              abs(track.value(at:t)-prior.value(at:t)-21.6*Double(f+1)/96) < 1e-8,
              "derived source frame and original 96-frame linear law")
    }
    try reopened.retouchSparseMohoAction(restored.id,row:.bone(id,.x),at:end.time,value:end.value)
    let reverse = try MohoOverlay.preview(reopened,original:output)
    let restoredBytes = try MohoExchange.prepared(reverse.output.bytes).0
    let originalBytes = try MohoExchange.prepared(bytes).0
    check(restoredBytes == originalBytes)
    try reverse.output.bytes.write(to:work.appendingPathComponent("Private-Moho-ActionEndpoint-Restored.moho"))
    var wrong = original, stroke = end
    stroke.value += 21.6
    try wrong.editActionTrack(clip.id,row:row,edit:.change(stroke))
    check((try? MohoOverlay.preview(wrong,original:source)) == nil,"generic endpoint edit does not silently change a first visible frame")
    for mode in ["ref","ease","first"] {
        typealias Raw = [String:Any]
        var doc = try MohoExchange.prepared(bytes).1
        var layers = doc["layers"] as! [Raw], rig = layers[0]["skeleton"] as! Raw, bones = rig["bones"] as! [Raw]
        var pos = bones[27]["anim_pos"] as! Raw, actions = pos["actions"] as! [Raw], data = actions[0]["pose"] as! Raw
        switch mode {
        case "ref": data["ref"] = true
        case "ease":
            var interp = data["interp"] as! [Raw]; interp[1]["im"] = 2; data["interp"] = interp
        default:
            var values = data["val"] as! [Raw]
            let a = values[0], b = values[1]
            let x = a["x"] as! Double, y = a["y"] as! Double
            values.insert(["x":x+((b["x"] as! Double)-x)/96,"y":y+((b["y"] as! Double)-y)/96],at:1)
            data["when"] = [0,1,96]; data["val"] = values
            var interp = data["interp"] as! [Raw]; interp.insert(interp[0],at:1); data["interp"] = interp
        }
        actions[0]["pose"] = data; pos["actions"] = actions; bones[27]["anim_pos"] = pos
        rig["bones"] = bones; layers[0]["skeleton"] = rig; doc["layers"] = layers
        let mutant = work.appendingPathComponent(UUID().uuidString+".mohoproj")
        try JSONSerialization.data(withJSONObject:doc).write(to:mutant)
        defer { try? FileManager.default.removeItem(at:mutant) }
        var draft = try MohoExchange.load(mutant).project
        let b = draft.bones.first(where:{ $0.name == "B28" })!, c = draft.actionList.first(where:{ $0.name == "B28" })!
        try draft.retouchSparseMohoAction(c.id,row:.bone(b.id,.x),at:end.time,value:end.value+21.6)
        check((try? MohoOverlay.preview(draft,original:mutant)) == nil,"refuse source mutation \(mode)")
    }
    print("PASS actual Kusi sparse ordinary action: 96 source-frame comparisons, four refusals, exact inverse")
}


func mohoCyclicRotationChecks(_ root:URL) throws {
    let source = root.appendingPathComponent("combi.moho")
    let original = try MohoExchange.load(source).project
    let d = original.bones.firstIndex(where:{ $0.name == "Rotation" })!
    let b = original.bones.firstIndex(where:{ $0.name == "B2" })!
    let driver = original.bones[d], t = original.frameClock.seconds(15), value = -15.416346210
    let key = driver.anim.rotation.keys.first(where:{ $0.time == t })!
    let sourceJSON = try MohoExchange.prepared(Data(contentsOf:source)).0
    var draft = original
    try draft.keySmartDriver(driver:driver.id,angle:value,time:t)
    let edited = try MohoOverlay.preview(draft,original:source)
    check(edited.receipt.changedValues == 1 && edited.receipt.preservedJSONBytes == 840141)
    let path = work.appendingPathComponent("Private-Moho-CyclicRotation-combi.moho")
    try edited.output.bytes.write(to:path)
    var copy = try MohoExchange.load(path).project
    var changed = 0
    for f in 0..<240 {
        let time = original.frameClock.seconds(f)
        let weight = f < 15 ? Double(f)/15 : max(0,Double(34-f)/19)
        let unbounded = driver.anim.rotation.value(at:time)+(value-key.value)*weight
        let limit = driver.constraints!
        let a = Pose(project:original,time:time), q = Pose(project:draft,time:time), r = Pose(project:copy,time:time)
        let target = q.boneHead(draft.bones[b]), prior = a.boneHead(original.bones[b])
        check(abs(q.dialRotations[driver.id]!-max(limit.minDeg,min(limit.maxDeg,unbounded))) <= 1e-8)
        check(r.boneHead(copy.bones[b]).distance(to:target) <= 1e-7)
        if target.distance(to:prior) > 1e-5 { changed += 1 }
    }
    check(changed == 33 && copy.bones[d].anim.rotation.keys.map(\.time) == driver.anim.rotation.keys.map(\.time))
    try copy.keySmartDriver(driver:copy.bones[d].id,angle:key.value,time:t)
    let reverted = try MohoOverlay.preview(copy,original:path)
    let restoredJSON = try MohoExchange.prepared(reverted.output.bytes).0
    check(restoredJSON == sourceJSON)
    try reverted.output.bytes.write(to:work.appendingPathComponent("Private-Moho-CyclicRotation-Inverse.moho"))
    for (time,ease) in [(1.0,Easing.linear),(t,.easeOut),(original.frameClock.seconds(34),.linear)] {
        var blocked = original
        try blocked.keySmartDriver(driver:driver.id,angle:-10,time:time,easing:ease)
        check((try? MohoOverlay.preview(blocked,original:source)) == nil,"no dense rebake of a cyclic original")
    }
    typealias Row = [String:Any]
    var mutant = try MohoExchange.prepared(Data(contentsOf:source)).1
    var roots = mutant["layers"] as! [Row], rig = roots[0]["skeleton"] as! Row
    var bones = rig["bones"] as! [Row], angle = bones[d]["anim_angle"] as! Row
    var interps = angle["interp"] as! [Row]
    interps[2]["future_easing"] = true; angle["interp"] = interps; bones[d]["anim_angle"] = angle
    rig["bones"] = bones; roots[0]["skeleton"] = rig; mutant["layers"] = roots
    let unknown = work.appendingPathComponent(UUID().uuidString+".mohoproj")
    defer { try? FileManager.default.removeItem(at:unknown) }
    try JSONSerialization.data(withJSONObject:mutant).write(to:unknown)
    var rejected = try MohoExchange.load(unknown).project
    try rejected.keySmartDriver(driver:rejected.bones[d].id,angle:value,time:t)
    check((try? MohoOverlay.preview(rejected,original:unknown)) == nil,"unknown interpolation cannot be flattened or rewritten")
    print("PASS official combi sparse mainline rotation: 240 motion/readback samples, 33 moving frames, full native inverse and four refusals")
}
