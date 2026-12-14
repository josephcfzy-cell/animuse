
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
