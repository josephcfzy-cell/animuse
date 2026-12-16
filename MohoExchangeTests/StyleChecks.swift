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
