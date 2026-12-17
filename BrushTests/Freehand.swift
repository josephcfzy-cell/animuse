
let pressurePen = AppModel()
pressurePen.project = blank()
pressurePen.brushFill = false; pressurePen.brushWidth = 40; pressurePen.brushColor = "#457AFC"
let flat = pressurePen.project
let knots = [Vec2(40,110),Vec2(132,110),Vec2(226,110),Vec2(324,110),Vec2(420,110)]
let forces = [0.2,0.2,1,0.35,0.35]
pressurePen.toolBegan(at:knots[0]*2,size:.zero,force:forces[0])
for i in 1..<knots.count { pressurePen.toolChanged(at:knots[i]*2,size:.zero,force:forces[i]) }
let previewShape = try pressurePen.legacyStrokeShape()
check(pressurePen.project == flat && !pressurePen.history.canUndo,"ordinary pencil previews without writes")
pressurePen.toolEnded()
let authored = pressurePen.project
let source = authored.layers[0].art!.shapes[0]
check(source == previewShape && source.ink!.stops.count == knots.count, "pressure peak retained at straight collinear anchor")
check(abs(source.ink!.stops[0].width-13.12)<0.0001 && abs(source.ink!.stops[2].width-40)<0.0001, "individual widths, not averaged")
check(pressurePen.history.undoStack.count == 1 && pressurePen.history.undo(current:authored,time:0)?.0 == flat)
check(pressurePen.history.redo(current:flat,time:0)?.0 == authored)
try save("Freehand-Pressure",authored)
print("PASS D08 EDIT: ordinary touch dispatch, same preview and committed editable ink; collinear peak, single undo/redo.")

pressurePen.brushFill = true; pressurePen.brushAppend = true
let outline = [Vec2(54,164),Vec2(169,165),Vec2(176,250),Vec2(47,251)]
pressurePen.toolBegan(at:outline[0]*2,size:.zero,force:0.2)
for i in 1..<outline.count { pressurePen.toolChanged(at:outline[i]*2,size:.zero,force:i==1 ? 1 : 0.3) }
pressurePen.toolEnded()
let filled = pressurePen.project
check(filled.layers.count == 1 && filled.layers[0].art!.shapes[1].commands.last == .close)
check(pressurePen.history.undoStack.count == 2 && pressurePen.history.undo(current:filled,time:0)?.0 == authored,"a second quick gesture is independently undoable")
check(filled.layers[0].art!.shapes[1].ink!.stops.first?.width == filled.layers[0].art!.shapes[1].ink!.stops.last?.width)
try save("Freehand-Filled",filled)
let pointer = try VectorBrush.freehand(knots,pressure:[],width:40,color:"#457AFC",smooth:true,closed:false)
check(pointer.ink == nil && pointer.strokeWidth == 40 && pointer.commands.count == 2,"constant finger fallback uses original simplified geometry")
let low = try VectorBrush.freehand(knots,pressure:Array(repeating:0.25,count:knots.count),width:40,color:"#457AFC",smooth:true,closed:false)
check(low.ink == nil && low.strokeWidth == 10)
reject { _ = try VectorBrush.freehand(knots,pressure:[0.1,0.2],width:40,color:"#457AFC",smooth:true,closed:false) }
reject { _ = try VectorBrush.freehand(knots,pressure:[0.1,0.2,.nan,1,1],width:40,color:"#457AFC",smooth:true,closed:false) }

var advanced = flat
let pressureID = try VectorBrush.apply(layerID:nil,tip:.freehand,points:knots,pressure:forces,width:40,color:"#457AFC",in:&advanced)
check(advanced.layer(pressureID)!.art!.shapes[0] == source,"typed and manual pressure art agree at identity")
let changedTip = try VectorBrush.footprint(tip:.freehand,points:knots,pressure:forces,width:40,color:"#457AFC",spacing:2,angle:45,seed:50)
check(changedTip.shapes == [source],"switching tips ignores irrelevant old angle or texture spacing")
let pIndex = advanced.layerIndex(pressureID)!
advanced.layers[pIndex].anim.scaleX.setKey(time:0,value:2)
advanced.layers[pIndex].anim.scaleY.setKey(time:0,value:2)
try VectorBrush.apply(layerID:pressureID,tip:.freehand,points:knots,pressure:forces,width:40,color:"#457AFC",in:&advanced)
check(advanced.layer(pressureID)!.art!.shapes[1].ink!.stops[2].width == 20,"uniform inverse-scale pressure compensation")
advanced.layers[pIndex].anim.scaleY.setKey(time:0,value:1)
let protectedShape = advanced
reject { try VectorBrush.apply(layerID:pressureID,tip:.freehand,points:knots,pressure:forces,width:40,color:"#457AFC",in:&advanced) }
check(advanced == protectedShape)
let timer = AppModel(); timer.project = blank(); timer.drawingGuide = .straight
timer.toolBegan(at:Vec2(30,30),size:.zero)
timer.toolChanged(at:Vec2(30,30),size:.zero)
timer.toolEnded()
check(timer.project.layers.isEmpty && !timer.history.canUndo,"tap in a straight guide must not create an empty layer")
print("PASS D08 REOPEN: plain and closed-filled project packs reopen, finger fallback unchanged, similarity preserves width, anisotropic edits safely refuse.")

// The same opt-in pressure opacity travels through the shelf, touch snapshot,
// portable source, sampled ribbons and a later non-destructive adjustment.
do {
    let initial = checks
    var preset = VectorBrush.Recipe()
    preset.tip = .freehand; preset.width = 40; preset.color = "#457AFC"
    let legacy = try JSONEncoder().encode(preset)
    check(!String(decoding:legacy,as:UTF8.self).contains("pressureOpacity"))
    check(try JSONDecoder().decode(VectorBrush.Recipe.self,from:legacy).activePressureOpacity == 0)
    preset.pressureOpacity = 80; preset.fixedWidth = true
    let saved = VectorBrush.Preset(id:UUID(),folder:"笔",name:"潮线",recipe:preset)
    check(VectorBrush.Preset.load(try JSONEncoder().encode([saved])) == [saved])
    var other = preset; other.tip = .chisel
    check(other.activePressureOpacity == 0 && !other.activeFixedWidth)
    other.pressureOpacity = 101
    check(!other.valid)
    let expected = try preset.preview(points:knots,pressure:forces)
    let shape = expected.shapes[0], stops = shape.ink!.stops
    check(shape.strokeHex == "#457AFC" && shape.strokeWidth == 40 && shape.commands == source.commands)
    check(stops.map(\.hex) == ["#457AFC5C","#457AFC5C","#457AFC","#457AFC7A","#457AFC7A"])
    check(stops.compactMap { $0.adjustablePressure?.force } == forces && stops.allSatisfy { $0.width == 40 })
    let rendered = try expected.drawingSlots(at:0).painted.shapes
    let codes = Set(rendered.dropFirst().map { Int((HexColor.parse($0.fillHex).a * 255).rounded()) })
    check(codes.contains(92) && codes.contains(122) && (codes.max() ?? 0) > 246 && codes.count > 20,
          "evaluated alpha varies on an equal-width path")
    var normal = preset; normal.fixedWidth = false
    let dynamic = try normal.preview(points:knots,pressure:forces).shapes[0]
    check(dynamic.ink!.stops.map(\.width) == source.ink!.stops.map(\.width))
    check(dynamic.ink!.stops.map(\.hex) == stops.map(\.hex))
    let same = try normal.preview(points:knots,pressure:Array(repeating:0.25,count:knots.count)).shapes[0]
    check(same.ink!.stops.allSatisfy { $0.hex == "#457AFC66" && $0.width == 10 } && same.strokeWidth == 10)
    let repeated = try preset.preview(points:[knots[0],knots[0],knots[1]],pressure:[0.1,0.9,0.25])
    check(repeated.shapes[0].ink!.stops.first?.adjustablePressure?.force == 0.9)
    let slight = try preset.preview(points:[Vec2(10,30),Vec2(110,30),Vec2(210,30)],pressure:[0.2,0.21,0.2])
    check(slight.shapes[0].ink!.stops.count == 3,"a small alpha peak on a fixed straight line is not discarded")

    let pen = AppModel(); pen.project = blank()
    let original = pen.project
    pen.useVectorBrush = true; pen.vectorBrush = preset
    pen.toolBegan(at:knots[0]*2,size:.zero,force:forces[0])
    check(pen.vectorTouch!.withoutForceSensor().recipe.activePressureOpacity == 0 && pen.vectorBrush == preset)
    pen.vectorBrush.pressureOpacity = 20 // old gesture remains bound to its recipe
    for i in 1..<knots.count { pen.toolChanged(at:knots[i]*2,size:.zero,force:forces[i]) }
    check(pen.project == original && !pen.history.canUndo)
    pen.toolEnded()
    let committed = pen.project
    check(committed.layers.first?.art?.shapes.first == shape)
    check(pen.history.undoStack.count == 1 && pen.history.undo(current:committed,time:0)?.0 == original)
    try save("Freehand-Opacity",committed)
    var updated = try ProjectFile.decode(JSONEncoder().encode(committed))
    for strength in [1,99,0,50,0,80] {
        try updated.layers[0].setPressureOpacity(shape:0,strength:strength)
        let result = updated.layers[0].art!.shapes[0]
        check(result.commands == shape.commands && result.strokeHex == shape.strokeHex)
        check(result.ink!.stops.map(\.width) == stops.map(\.width))
        check(result.ink?.pressureSummary?.strength == strength)
        if strength == 0 { check(result.ink!.stops.allSatisfy { $0.hex == "#457AFC" }) }
    }
    check(updated == committed,"repeated alpha adjustments do not accumulate rounding")
    try updated.layers[0].setInkStop(shape:0,command:0,width:17,hex:"#1122335C")
    try updated.layers[0].setInkStop(shape:0,command:1,width:30,hex:"#293154E0")
    try updated.layers[0].setInkStop(shape:0,command:4,width:6,hex:"#FEDCBA19",time:0.25)
    try updated.layers[0].setInkEdge(shape:0,command:3,hidden:true)
    try updated.layers[0].setInkKey(shape:0,time:0.25,start:0.1,end:0.7,widthScale:1.25)
    try updated.layers[0].setPressureOpacity(shape:0,strength:100)
    let newInk = updated.layers[0].art!.shapes[0].ink!
    check(newInk.pressureSummary?.count == 4)
    check(newInk.stops[0].hex == "#11223333" && newInk.stops[0].width == 17)
    check(newInk.stops[1].hex == "#293154E0" && newInk.stops[1].pressure == nil)
    check(newInk.stops.last?.hex == "#FEDCBA19" && newInk.stops.last?.time == 0.25)
    check(newInk.hiddenEdges == [3] && newInk.keys.first?.widthScale == 1.25)
    try save("Freehand-Opacity-Tuned",updated)
    var old = authored
    reject { try old.layers[0].setPressureOpacity(shape:0,strength:50) }
    check(old == authored && source.ink?.pressureSummary == nil,"never derive input pressure from old widths")
    var damaged = expected; damaged.shapes[0].ink!.stops[0].pressure = .init(force:1.01,strength:80)
    reject { try damaged.validateInk() }
    damaged = expected; damaged.shapes[0].ink!.stops[0].pressure = .init(force:0.2,strength:101)
    reject { try damaged.validateInk() }
    let beforeFailure = updated
    for strength in [-1,101] { reject { try updated.layers[0].setPressureOpacity(shape:0,strength:strength) } }
    reject { _ = try preset.preview(points:knots,pressure:[]) }
    reject { _ = try VectorBrush.footprint(tip:.blob,points:knots,pressure:forces,width:5,color:"#112233",pressureOpacity:25) }
    reject { _ = try VectorBrush.apply(layerID:nil,tip:.freehand,points:knots,pressure:Array(repeating:0,count:knots.count),
                                       width:4,pressureOpacity:100,in:&updated) }
    check(beforeFailure == updated)
    print("PASS pressure opacity: \(checks-initial) capture, rendered ribbons, preset, gesture, archive, no-drift retune and rejection checks.")
}

// Independent signed pressure colour: authored RGB is the source of every
// adjustment, while the already materialised RGBA drives existing renderers.
do {
    let start = checks
    var art = blank()
    _ = try VectorBrush.apply(layerID:nil,tip:.freehand,points:knots,pressure:forces,width:40,
                              color:"#457AFC",pressureOpacity:80,fixedWidth:true,in:&art)
    let base = art
    let hsv = InkStop.Drift(hue:120,saturation:-20,value:-30)
    let original = art.layers[0].art!.shapes[0]
    let oldStops = original.ink!.stops
    check(original.ink?.driftSummary?.count == 5 && original.ink?.driftSummary?.shifted == 0)
    try art.layers[0].setPressureDrift(shape:0,drift:hsv)
    let edited = art.layers[0].art!.shapes[0], stops = edited.ink!.stops
    check(stops.map(\.hex) == ["#5C4AED5C","#5C4AED5C","#B0536E","#8A4DE17A","#8A4DE17A"])
    check(stops.compactMap { $0.adjustablePigment?.source } == Array(repeating:"#457AFC",count:5))
    check(stops.compactMap { $0.adjustablePressure?.force } == forces)
    check(edited.commands == original.commands && edited.strokeHex == original.strokeHex &&
          stops.map(\.width) == oldStops.map(\.width))
    let summary = edited.ink!.driftSummary!
    check(summary.drift == hsv && summary.shifted == 5 && summary.command == 2 && summary.baseRGBA == "#B0536E")
    let prior = try base.layers[0].art!.drawingSlots(at:0).painted.shapes
    let painted = try art.layers[0].art!.drawingSlots(at:0).painted.shapes
    check(painted.map(\.commands) == prior.map(\.commands))
    check(painted.map { HexColor.parse($0.fillHex).a } == prior.map { HexColor.parse($0.fillHex).a })
    check(painted.contains { $0.fillHex == "#5C4AED5C" } && painted.contains { $0.fillHex == "#8A4DE17A" })
    try save("Freehand-Drift",art)
    let reopened = try ProjectFile.decode(JSONEncoder().encode(art))
    var repeatEdit = reopened
    let isolated: [(InkStop.Drift,String)] = [
        (.init(hue:120),"#FC457A"),(.init(saturation:-100),"#FCFCFC"),
        (.init(value:-50),"#223C7D"),(.init(hue:-120,saturation:20,value:10),"#57FF13")
    ]
    for (target,expected) in isolated {
        try repeatEdit.layers[0].setPressureDrift(shape:0,drift:target)
        check(repeatEdit.layers[0].art!.shapes[0].ink!.stops[2].hex == expected)
    }
    try repeatEdit.layers[0].setPressureDrift(shape:0,drift:hsv)
    check(repeatEdit == reopened,"retuning from stored source avoids cumulative quantisation")
    try repeatEdit.layers[0].setPressureDrift(shape:0,drift:.init())
    check(repeatEdit == base,"zero restores authored colours and metadata")
    try repeatEdit.layers[0].setPressureOpacity(shape:0,strength:0)
    try repeatEdit.layers[0].setPressureDrift(shape:0,drift:hsv)
    var reversed = reopened
    try reversed.layers[0].setPressureOpacity(shape:0,strength:0)
    check(reversed == repeatEdit,"opacity and pigment controls commute")
    check(reversed.layers[0].art!.shapes[0].ink!.stops.allSatisfy { $0.hex.count == 7 })

    var local = reopened
    try local.layers[0].setInkStop(shape:0,command:0,width:10,hex:"#1122335C")
    try local.layers[0].setInkStop(shape:0,command:1,width:20,hex:"#5C4AED00")
    try local.layers[0].setInkStop(shape:0,command:2,width:30,hex:"#B0536EFF")
    try local.layers[0].setInkStop(shape:0,command:4,width:2,hex:"#08F2CCAC",time:0.5)
    try local.layers[0].setInkEdge(shape:0,command:3,hidden:true)
    try local.layers[0].setInkKey(shape:0,time:0.5,start:0.1,end:0.7,widthScale:0.4)
    let modified = local.layers[0].art!.shapes[0].ink!
    check(modified.pressureSummary?.count == 4 && modified.driftSummary?.count == 3)
    try local.layers[0].setPressureDrift(shape:0,drift:.init(hue:120))
    let reset = local.layers[0].art!.shapes[0].ink!
    check(reset.stops[0] == modified.stops[0] && reset.stops[1] == modified.stops[1])
    check(reset.stops[2].hex == "#FC457AFF" && reset.stops[2].width == 30)
    check(reset.stops.last == modified.stops.last && reset.keys == modified.keys &&
          reset.hiddenEdges == modified.hiddenEdges)
    try local.layers[0].setPressureOpacity(shape:0,strength:100)
    check(local.layers[0].art!.shapes[0].ink!.stops[0].hex == "#11223333")
    check(local.layers[0].art!.shapes[0].ink!.stops[1].hex == "#5C4AED00")
    check(try ProjectFile.decode(JSONEncoder().encode(local)) == local)

    // No defaults from the pen swatch or widths, even for previous captures
    // that carry alpha pressure but do not store original RGB.
    var legacy = base
    for i in oldStops.indices { legacy.layers[0].art!.shapes[0].ink!.stops[i].pressure?.pigment = nil }
    let old = try ProjectFile.decode(JSONEncoder().encode(legacy))
    check(old.layers[0].art!.shapes[0].ink!.pressureSummary?.count == 5)
    reject { try legacy.layers[0].setPressureDrift(shape:0,drift:hsv) }
    check(legacy == old)
    try legacy.layers[0].setPressureOpacity(shape:0,strength:30)
    check(legacy.layers[0].art!.shapes[0].ink!.pressureSummary?.strength == 30)
    var noForce = authored
    reject { try noForce.layers[0].setPressureDrift(shape:0,drift:hsv) }
    check(noForce == authored)
    let bad: [InkStop.Drift] = [.init(hue:-181),.init(hue:181),.init(saturation:-101),
                                .init(saturation:101),.init(value:-101),.init(value:101)]
    for drift in bad {
        reject { try art.layers[0].setPressureDrift(shape:0,drift:drift) }
        check(art == reopened)
    }
    var clear = blank()
    _ = try VectorBrush.apply(layerID:nil,tip:.freehand,points:knots,pressure:[0,0,1,0.35,0.35],
                              width:40,color:"#FFFF00",pressureOpacity:100,fixedWidth:true,in:&clear)
    try clear.layers[0].setPressureDrift(shape:0,drift:.init(hue:-60))
    let translucent = clear.layers[0].art!.shapes[0].ink!
    check(translucent.stops.first?.hex == "#FFFF0000" && translucent.driftSummary?.count == 5)
    check(translucent.stops[2].hex == "#FF0000" && translucent.driftSummary?.shifted == 3)
    check(InkStop.Pigment(source:"#808080",drift:.init(hue:-120,saturation:100)).rgb(force:1) == "#000080")
    check(InkStop.Pigment(source:"#000000",drift:.init(value:100)).rgb(force:1) == "#FFFFFF")
    var corrupted = art.layers[0].art!
    corrupted.shapes[0].ink!.stops[0].pressure?.pigment = .init(source:"#12345Q")
    reject { try corrupted.validateInk() }
    var stale = reopened
    stale.layers[0].art!.shapes[0].ink!.stops[1].hex = "#0111225C"
    try stale.layers[0].setPressureDrift(shape:0,drift:.init())
    check(stale.layers[0].art!.shapes[0].ink!.stops[1].hex == "#0111225C","stale pigment link never overrides RGBA")
    print("PASS pressure colour: \(checks-start) signed HSV, RGBA, geometry, archives and ownership checks.")
}

// A target colour sets a relative drift. Replacing the primary afterward
// must not pin the endpoint to the original target or requantise a dab.
do {
    let start = checks
    var p = blank()
    _ = try VectorBrush.apply(layerID:nil,tip:.freehand,points:knots,pressure:forces,width:40,
                              color:"#FF0000",pressureOpacity:80,fixedWidth:true,in:&p)
    let before = p
    try p.layers[0].setPressureSwatch(shape:0,choice:.full("#00ff00"))
    let green = p
    let initial = p.layers[0].art!.shapes[0].ink!
    check(initial.driftSummary?.drift == InkStop.Drift(hue:120))
    check(initial.driftSummary?.fullRGB == "#00FF00")
    check(initial.stops.map(\.hex) == ["#FF66005C","#FF66005C","#00FF00","#FFB3007A","#FFB3007A"])
    try p.layers[0].setPressureSwatch(shape:0,choice:.primary("#0000FF"))
    let shifted = p.layers[0].art!.shapes[0]
    let stops = shifted.ink!.stops
    check(shifted.strokeHex == "#0000FF" && shifted.ink?.driftSummary?.fullRGB == "#FF0000")
    check(stops.map(\.hex) == ["#6600FF5C","#6600FF5C","#FF0000","#B300FF7A","#B300FF7A"])
    check(stops.map(\.width) == initial.stops.map(\.width) && stops.compactMap { $0.pressure?.force } == forces)
    let geometry = try p.layers[0].art!.drawingSlots(at:0).painted.shapes
    let prior = try green.layers[0].art!.drawingSlots(at:0).painted.shapes
    check(geometry.map(\.commands) == prior.map(\.commands))
    check(geometry.map { HexColor.parse($0.fillHex).a } == prior.map { HexColor.parse($0.fillHex).a })
    check(geometry.contains { $0.fillHex == "#6600FF5C" })
    var restored = try ProjectFile.decode(JSONEncoder().encode(p))
    try restored.layers[0].setPressureSwatch(shape:0,choice:.primary("#FF0000"))
    check(restored == green)
    try restored.layers[0].setPressureDrift(shape:0,drift:.init())
    check(restored == before)
    check(InkStop.Swatch.relative(from:"#FF0000",to:"#FF00FF") == InkStop.Drift(hue:-60))
    check(InkStop.Swatch.relative(from:"#FFFFFF",to:"#000000") == InkStop.Drift(value:-100))
    check(InkStop.Swatch.relative(from:"#00FF00",to:"#FFFFFF") == InkStop.Drift(saturation:-100))
    check(InkStop.Swatch.relative(from:"#FF0000",to:"#00FFFF") == InkStop.Drift(hue:180))
    check(InkStop.Swatch.relative(from:"#FFFFFF",to:"#0000FF") == InkStop.Drift(hue:-120,saturation:100))
    for choice: InkStop.Swatch in [.primary("#0000FF"),.primary("FFFFFF"),.primary("#11223344"),
                                    .full("#FF0000"),.full("#Q0FF00")] {
        let original = p
        reject { try p.layers[0].setPressureSwatch(shape:0,choice:choice) }
        check(original == p,"reject malformed or unchanged swatch without mutation")
    }
    try p.layers[0].setInkStop(shape:0,command:0,width:8,hex:"#1234565C")
    try p.layers[0].setInkStop(shape:0,command:1,width:9,hex:"#6600FF99")
    try p.layers[0].setInkStop(shape:0,command:4,width:12,hex:"#12345678",time:0.25)
    try p.layers[0].setInkKey(shape:0,time:0.25,start:0.1,end:0.85,widthScale:0.8)
    let mixed = p.layers[0].art!.shapes[0].ink!
    try p.layers[0].setPressureSwatch(shape:0,choice:.primary("#FFFF00"))
    let next = p.layers[0].art!.shapes[0].ink!
    check(next.driftSummary?.count == 3 && next.stops[2].hex == "#00FFFF")
    check(next.stops[0] == mixed.stops[0] && next.stops[1] == mixed.stops[1])
    check(next.keys == mixed.keys && next.stops.last == mixed.stops.last)
    try p.layers[0].removeInkStop(shape:0,command:3)
    let incomplete = p
    reject { try p.layers[0].setPressureSwatch(shape:0,choice:.primary("#22BBCC")) }
    check(p == incomplete,"fallback pen would recolour an unowned anchor")
    var mismatch = before
    mismatch.layers[0].art!.shapes[0].strokeHex = "#F0F0F0"
    reject { try mismatch.layers[0].setPressureSwatch(shape:0,choice:.full("#00FF00")) }
    print("PASS pressure colour chooser and relative rebase: \(checks-start) checks")
}
