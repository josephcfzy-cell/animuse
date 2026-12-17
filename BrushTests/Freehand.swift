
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
