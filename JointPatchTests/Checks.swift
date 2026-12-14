func check(_ ok: Bool, _ description: String) {
    guard ok else { fatalError(description) }
    print("PASS", description)
}
let generated = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let bodyColor = "#F78C47", outlineColor = "#4A2A40"
func l(_ name:String, _ order:Int, _ commands:[PathCommand], bone: UUID? = nil, color: String = "#F78C47", stroke: String? = "#4A2A40") -> Layer {
    let art = VectorArt(shapes:[VectorShape(fillHex:color,strokeHex:stroke,strokeWidth:4,commands:commands)])
    return Layer(name:name,kind:.vector,order:order,art:art,bounds:art.bounds,boundBoneIDs:bone.map { [$0] } ?? [],bindingMode:.rigid)
}
var project = Project()
project.name = "Workshop · articulated arm"
project.canvasWidth = 220; project.canvasHeight = 140
project.fps = 24; project.duration = 2
project.transparentBackground = true
let wrist = Bone(name:"Shoulder",head:Vec2(92,70),length:55)
project.bones = [wrist]
let body = l("Jacket body",0,Shapes.ellipse(center:Vec2(66,70),rx:44,ry:37))
let sleeve = l("Hinged sleeve",1,Shapes.rect(Rect(minX:92,minY:56,maxX:160,maxY:84)),bone:wrist.id)
let witness = l("Unrelated witness",2,Shapes.circle(center:Vec2(192,95),r:7),color:"#579CBE",stroke:nil)
project.layers = [body,sleeve,witness]
project.bones[0].anim.rotation.setKey(time:0, value:0)
project.bones[0].anim.rotation.setKey(time:1, value:30)
let baseline = project
let model = AppModel(); model.project = baseline
let missing = UUID()
do {
    _ = try model.editJointPatch(.create(name:"bad", source:missing, bone:wrist.id, offset:.zero, radius:13, color:bodyColor))
    fatalError("unknown stencil accepted")
} catch { check(model.project == project && model.writes == 0, "reject missing stencil atomically") }
do {
    _ = try model.editJointPatch(.create(name:"bad", source:body.id, bone:wrist.id, offset:Vec2(.nan,0), radius:13, color:bodyColor))
    fatalError("NaN accepted")
} catch { check(model.project == project && model.writes == 0, "reject malformed numeric input atomically") }
let patch = try model.editJointPatch(.create(name:"Shoulder seam", source:body.id, bone:wrist.id, offset:Vec2(6,0), radius:20,color:bodyColor))
project = model.project
check(project.layers.count == 4 && project.layers.prefix(3).elementsEqual(baseline.layers), "patch is an independent edit; do not rewrite original art")
check(model.pauses == 1 && model.writes == 1, "real AppModel entry creates a single transaction")
let seam = project.layer(patch)!
check(seam.maskLayerID == body.id && seam.boundBoneIDs == [wrist.id] && seam.bindingMode == .rigid && seam.order > witness.order, "patch references moving vectors and joint")
let posed = Pose(project:project, time:1)
let c = posed.skinMatrix(forBone:wrist.id).apply(Vec2(98,70))
check(abs(c.x - (92 + 6 * cos(.pi/6))) < 1e-6 && abs(c.y - 73) < 1e-6, "patch follows true posed joint and angular offset")
let copy = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project))
check(copy == project && copy.layer(patch)?.jointPatch?.color == bodyColor, "JSON retains editable fields and live references")
var target = Project(name:"New shot")
let lid = try LinkedScenes.attach(source:project,sourceID:"source.animuse",hostID:"target.animuse",to:&target)
let table = target.linkedSceneList.first { $0.id == lid }!
let copiedLayer = target.layer(table.layers[patch])!
check(copiedLayer.jointPatch?.source == table.layers[body.id] && copiedLayer.jointPatch?.bone == table.bones[wrist.id],
      "linked copy remaps both seam references")
check(Pose(project:target,time:1).isVisible(copiedLayer),"linked patch remains visible at a moving frame")

_ = try model.editJointPatch(.adjust(id:patch, offset:Vec2(7,2),radius:11,color:"#334455"))
check(model.project.layer(patch)?.jointPatch?.radius == 11 && model.project.layer(patch)?.jointPatch?.offset == Vec2(7,2), "edit existing ID and retain stencil")
check(model.project.layer(body.id) == body && model.project.layer(sleeve.id) == sleeve, "patch editing never mutates source or foreground")
_ = try model.editJointPatch(.remove(id:patch))
check(model.project == baseline && model.writes == 3, "deleting restores exact baseline")
var orphan = project
orphan.layers.removeAll { $0.id == body.id }
check(!Pose(project:orphan,time:1).isVisible(seam), "malformed orphan cannot display unclipped cap")
var hidden = project
hidden.layers[0].visible = false
check(!Pose(project:hidden,time:1).isVisible(seam), "hidden source does not leave a floating disc")
var cleanup = project
cleanup.removeLayer(body.id)
check(cleanup.layer(patch) == nil, "normal source delete removes legacy dependencies")
cleanup = project
cleanup.removeBone(wrist.id)
check(cleanup.layer(patch) == nil, "normal bone delete removes dependent patch")
for (name,p) in [("Joint-Patch-Before",baseline),("Joint-Patch-After",project)] {
    try HTMExport.encode(project:p, audio:nil).write(to:generated.appendingPathComponent(name+".html"), atomically:true, encoding:.utf8)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
    try encoder.encode(p).write(to:generated.appendingPathComponent(name+".animuse"))
}

// A source-only render is a spatial oracle: a valid patch reproduces exactly
// that paint at the joint, not a flat sample or a gradient rebased to the disc.
func ramp(_ t: Double, radial: Bool = false) -> Gradient {
    let stops = [GradientStop(offset:0,hex:t == 0 ? "#FFDD33":"#8844DD"),
                 GradientStop(offset:0.55+t*0.21,hex:t == 0 ? "#5930FF":"#FF3020"),
                 GradientStop(offset:1,hex:t == 0 ? "#FF0A3A":"#15FFCF")]
    if radial { return Gradient(stops:stops,start:Vec2(0.64,0.5),end:Vec2(0.58+t*0.1,0.48),radial:true,radius:0.4+t*0.17) }
    return Gradient(stops:stops,start:Vec2(0,t*0.3),end:Vec2(1,0.4+t*0.28))
}
func artBoard(_ radial: Bool) throws -> Project {
    var p = baseline
    p.name = radial ? "活动补片 · 径向" : "活动补片 · 斜向"
    let pin = l("Top badge",3,Shapes.circle(center:Vec2(98,66),r:3),color:"#A8FF14",stroke:nil)
    p.layers.append(pin)
    try p.setPaintStyle(layerID:body.id,shape:0,name:"Pulse",gradient:ramp(0,radial:radial))
    try p.setPaintStyle(layerID:body.id,shape:0,name:"Pulse",gradient:ramp(1,radial:radial),time:1)
    p.layers[0].anim.x.setKey(time:0,value:0)
    p.layers[0].anim.x.setKey(time:1,value:5)
    p.layers[0].anim.rotation.setKey(time:0,value:0)
    p.layers[0].anim.rotation.setKey(time:1,value:7)
    p.layers[0].pivot = Vec2(66,70)
    var shape = p.layers[0].art!
    shape.shapes.append(VectorShape(fillHex:"#17AA71", strokeHex:"#442233", strokeWidth:2,
        commands:Shapes.rect(Rect(minX:81,minY:59,maxX:94,maxY:65))))
    shape.bounds = VectorArt.computeBounds(shape.shapes)
    p.layers[0].art = shape; p.layers[0].bounds = shape.bounds
    try p.layers[0].capturePointKey(at:0)
    let warped = shape.transformed(by: .translation(Vec2(1,1)))
    try p.layers[0].keyVectorArt(warped,at:1)
    return p
}
func publish(_ p: Project, _ name: String) throws {
    let html = HTMExport.encode(project:p,audio:nil,options:.init(fps:p.fps,everySourceFrame:true))
    precondition(!html.isEmpty,"empty "+name)
    try html.write(to:generated.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
    for f in [0,12,24] {
        let image = try StandaloneSVG.encode(p,time:p.frameClock.seconds(f))
        try image.write(to:generated.appendingPathComponent("\(name)-\(f).svg"))
    }
}
for radial in [false,true] {
    let source = try artBoard(radial)
    let prefix = radial ? "Radial" : "Linear"
    let vm = AppModel(); vm.project = source
    let operation = JointPatch.Edit.create(name:"Live cap",source:body.id,bone:wrist.id,offset:Vec2(5,0),radius:17,
                                         color:"",liveFill:true,above:sleeve.id)
    var preview = source
    let previewID = try JointPatch.apply(operation,in:&preview)
    check(vm.project == source && !vm.history.canUndo && preview.layer(previewID)?.jointPatch?.liveFill == true,
          prefix + " preview leaves source and history pristine")
    let id = try vm.editJointPatch(operation)
    let draft = vm.project
    let cap = draft.layer(id)!
    check(draft.renderOrder.map(\.name) == ["Jacket body","Hinged sleeve","Live cap","Unrelated witness","Top badge"],
          prefix + " patch inserted above sleeve but below front accessories")
    check(vm.history.undoStack.count == 1 && vm.history.undo(current:draft,time:0)?.0 == source &&
          vm.history.redo(current:source,time:0)?.0 == draft, prefix + " one undo/redo includes the order change")
    let path = generated.appendingPathComponent(prefix+".animuse-pack")
    try ProjectPack.save(draft,audioURL:nil,to:path)
    let reopened = try ProjectPack.load(Data(contentsOf:path)).0
    check(draft == reopened && cap.samplesVectorGeometry && reopened.layer(id)?.jointPatch?.liveFill == true,
          prefix + " real project pack preserves choice and live links")
    var stillJoint = reopened
    stillJoint.bones[0].anim = BoneAnimation()
    check(AnimatedLayerIndex(stillJoint).authored.contains(id),prefix + " source motion marks a still joint as animated")
    check(cap.art?.shapes.first?.fillHex == "#00000000",prefix + " unsupported readers see no raw construction disc")
    var malformed = reopened
    malformed.layers[malformed.layerIndex(id)!].jointPatch?.bone = UUID()
    do {
        _ = try ProjectFile.decode(JSONEncoder().encode(malformed))
        fatalError("dangling joint accepted")
    } catch { check(true,prefix + " broken binding rejected on reopen") }
    var cache:RenderInputs?
    var transitions = 0
    for f in 0...24 {
        let t = reopened.frameClock.seconds(f)
        let pose = Pose(project:reopened,time:t)
        let native = RenderInputs.pointFrame(layer:cap,pose:pose)!
        let fill = native.jointFill!
        let sample = VectorPointPose(layer:reopened.layer(body.id)!,pose:pose)!
        precondition(fill.art.shapes.count == 2 && fill.art.shapes.allSatisfy { $0.strokeHex == nil && $0.ink == nil })
        precondition(fill.art.shapes[0].gradient == reopened.paintStyles[0].sample(at:t))
        precondition(fill.art.shapes[0].commands == sample.posed.shapes[0].commands)
        let m = (pose.layerTransform[id] ?? .identity) * fill.sourceToPatch
        let actual = m.apply(Vec2(92,70))
        precondition(actual.distance(to:sample.world.apply(Vec2(92,70))) < 1e-6)
        if cache != nil && cache != native { transitions += 1 }
        cache = native
    }
    check(transitions == 24,prefix + " 25 exact native cache inputs: original moving paint space, no stroke")
    var subject = source
    subject.layers.removeAll { $0.id != body.id }
    try publish(subject,prefix+"-Source")
    try publish(source,prefix+"-Before")
    try publish(reopened,prefix+"-After")
    var changed = reopened
    try changed.setPaintStyle(layerID:body.id,shape:0,name:"Pulse",gradient:ramp(1,radial:radial))
    let changedPaint = RenderInputs.pointFrame(layer:cap,pose:Pose(project:changed,time:0))?.jointFill
    check(changedPaint?.art.shapes[0].gradient == ramp(1,radial:radial) && changed.layer(id) == cap,
          prefix + " changing source paint after reopen refreshes cap without editing it")
    var invalid = reopened
    invalid.layers[0].visible = false
    check(!Pose(project:invalid,time:0).isVisible(cap),prefix + " missing source visibility never reveals fallback")
    invalid = reopened
    invalid.layers[0].anim.opacity.setKey(time:0,value:0.6)
    check(!Pose(project:invalid,time:0).isVisible(cap),prefix + " source opacity cannot leak an opaque disc")
    do {
        _ = try vm.editJointPatch(.adjust(id:id,offset:.zero,radius:30,color:"",liveFill:true,above:body.id))
        fatalError("self-cover accepted")
    } catch { check(vm.project == draft && vm.writes == 1, prefix + " wrong draw order rejected atomically") }
    _ = try vm.editJointPatch(.adjust(id:id,offset:Vec2(1,3),radius:14,color:"#FF88AB",source:sleeve.id))
    check(vm.project.layer(id)?.jointPatch?.liveFill == nil && vm.project.layer(id)?.maskLayerID == sleeve.id,
          prefix + " retarget and restore manual pigment on same editable patch")
}
let legacyBytes = try JSONEncoder().encode(project)
check(!String(decoding:legacyBytes,as:UTF8.self).contains("liveFill"),"manual files need no new field")
var unfilled = baseline
unfilled.layers[0].art?.shapes[0].fillHex = "#00000000"
let untouched = unfilled
do {
    try JointPatch.apply(.create(name:"No paint",source:body.id,bone:wrist.id,offset:.zero,radius:15,color:"",liveFill:true),in:&unfilled)
    fatalError("ink-only source accepted")
} catch { check(unfilled == untouched,"ink-only source rejects live mode without mutation") }
