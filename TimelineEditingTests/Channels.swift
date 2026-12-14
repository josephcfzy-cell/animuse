
// T11. Muting the receiver and muting the source have different meanings.
// Exercise the real commands, authored drawings, placements and an exact export.
do {
    let before = checks
    var project = Project(name:"逐格换画")
    project.canvasWidth = 192; project.canvasHeight = 96
    project.duration = 2; project.fps = 24
    func dot(_ x:Double,_ color:String) -> VectorArt {
        VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.circle(center:Vec2(x,48),r:23))])
    }
    var sw = Layer(name:"眼神",kind:.switchLayer,order:1)
    let a = dot(48,"#FF0000"), b = dot(48,"#00FF00")
    let open = Layer(name:"睁",kind:.vector,parentID:sw.id,order:1,art:a,bounds:a.bounds)
    let shut = Layer(name:"闭",kind:.vector,parentID:sw.id,order:2,art:b,bounds:b.bounds)
    sw.childIDs = [open.id,shut.id]
    // At t == 0 the authored key intentionally differs from the setup value.
    sw.anim.switchIndex.keys = [.init(time:0,value:1), .init(time:0.5,value:0)]
    project.layers = [sw,open,shut]
    let celID = try CelExposure.create(name:"火花",in:&project)
    let first = project.layer(celID)!.childIDs[0]
    let second = try CelExposure.stamp(rootID:celID,at:0.5,mode:.blank,in:&project)
    for (id,tone) in [(first,"#0000FF"),(second,"#FFFF00")] {
        let drawing = dot(144,tone)
        let i = project.layerIndex(id)!
        project.layers[i].art = drawing
        project.layers[i].bounds = drawing.bounds
    }
    let clip = try ActionLibrary.capture(project,name:"回看",from:0,to:1)
    try project.storeAction(clip)
    try project.linkAction(clipID:clip.id,name:"重现",start:1,duration:1)
    let eye = TimelineChannel.switchLayer(sw.id), flame = TimelineChannel.switchLayer(celID)
    let editor = AppModel()
    editor.project = project
    editor.currentTime = 1.25
    let marks:Set<TimelineKey> = [TimelineKey(row:eye,keyID:sw.anim.switchIndex.keys[0].id),
                                   TimelineKey(row:flame,keyID:project.layer(celID)!.anim.switchIndex.keys[1].id)]
    editor.selectedKeys = marks
    let labels = Keyframe.EditorialLabel.allCases
    expect(labels.count == 11 && Set(labels.map(\.title)).count == 11,"all key label choices")
    for label in labels {
        editor.labelTimelineKeys(label)
        let loaded = try ProjectFile.decode(JSONEncoder().encode(editor.project))
        expect(marks.allSatisfy { ref in
            ref.row.track(in:loaded)?.keys.first(where: { $0.id == ref.keyID })?.editorialLabel == label
        },"group label roundtrip")
        expect(Pose(project:loaded,time:1.25).isVisible(shut),"label cannot mute artwork")
    }
    editor.labelTimelineKeys(nil)
    expect(editor.project == project,"metadata-only edit reversible")
    editor.setTimelineMute(true,row:eye)
    let one = editor.project
    editor.setTimelineMute(true,row:flame)
    let both = editor.project, count = editor.history.undoStack.count
    editor.setTimelineMute(true,row:flame)
    expect(editor.history.undoStack.count == count && editor.project == both,"no second commit")
    expect(editor.history.undo(current:both,time:1.25)?.0 == one,"undo one mute")
    expect(editor.history.redo(current:one,time:1.25)?.0 == both,"redo one mute")
    expect(both.actionList == project.actionList && both.actionInstanceList == project.actionInstanceList,"links unmodified")
    for row in [eye,flame] {
        expect(row.track(in:both)?.keys == row.track(in:project)?.keys,"all authored cut IDs kept")
    }
    let exported = URL(fileURLWithPath:ProcessInfo.processInfo.environment["ANIMUSE_CHANNEL_OUTPUT"]!,isDirectory:true)
    let url = exported.appendingPathComponent("switch-mute.animuse-pack")
    try ProjectPack.save(both,audioURL:nil,to:url)
    editor.project = try ProjectPack.load(Data(contentsOf:url)).0
    expect(editor.project == both,"pack equality")
    let dormant = try CelExposure.sheetCells(rootID:celID,startFrame:0,count:24,in:both)
    expect(dormant.map(\.drawingIndex) == Array(repeating:0,count:12)+Array(repeating:1,count:12),"sheet keeps dormant exposures")
    let saved = try ActionLibrary.capture(both,name:"原轨剪取",from:0.25,to:0.75)
    expect(saved.layers[sw.id]?.switchIndex.defaultValue == 1 && saved.layers[sw.id]?.switchIndex.isMuted == true,
           "slice captures held drawing, not setup sample")
    var blocked = both
    do {
        _ = try CelExposure.append(dot(144,"#FFFFFF").shapes[0],rootID:celID,at:0.5,in:&blocked)
        fatalError("must not paint the wrong drawing")
    } catch CelExposure.Problem.muted { expect(blocked == both,"implicit drawing write rejected") }
    editor.setTimelineMute(false,row:eye); editor.setTimelineMute(false,row:flame)
    let restored = editor.project
    expect(restored == project,"unmute is lossless")
    try editor.applyActionPlacement(.editTrack(clip:clip.id,row:eye,edit:.mute(true)))
    try editor.applyActionPlacement(.editTrack(clip:clip.id,row:flame,edit:.mute(true)))
    let sourceOff = editor.project
    expect(sourceOff.layers == project.layers && sourceOff.actionInstanceList == project.actionInstanceList,"source only")
    try editor.applyActionPlacement(.editTrack(clip:clip.id,row:eye,edit:.mute(false)))
    try editor.applyActionPlacement(.editTrack(clip:clip.id,row:flame,edit:.mute(false)))
    expect(editor.project == project,"source restored")
    for (key,state) in [("live",project),("one",one),("both",both),("source",sourceOff),("restored",restored)] {
        for frame in 0..<48 {
            let pose = Pose(project:state,time:Double(frame)/24)
            let alt = (frame < 12 || (frame >= 24 && frame < 36 && key != "source"))
            let closed = key != "both" && key != "one" && alt
            let yellow = key != "both" && !alt
            expect(pose.isVisible(shut) == closed && pose.isVisible(open) != closed,"switch pose")
            expect(PSDLayerVisibility.isVisible(shut,in:pose) == closed,"switch PSD")
            expect(pose.activeChild[celID] == (yellow ? second : first),"drawing pose")
            expect(PSDLayerVisibility.isVisible(state.layer(second)!,in:pose) == yellow,"drawing PSD")
        }
        let page = HTMExport.encode(project:state,audio:nil,options:.init(fps:24,everySourceFrame:true))
        try page.write(to:exported.appendingPathComponent(key+".html"),atomically:true,encoding:.utf8)
    }
    var only = project
    only.layers[0].anim.switchIndex.keys = []
    expect(TimelineEditing.channels(in:only).contains(eye),"placed-only channel appears")
    try TimelineEditing.setMuted(true,for:eye,in:&only)
    expect(Pose(project:only,time:1.25).isVisible(open),"placed-only destination silenced")
    only.actionInstances = nil
    expect(TimelineEditing.channels(in:only).contains(eye),"empty muted channel still reachable")
    try TimelineEditing.setMuted(false,for:eye,in:&only)
    expect(!TimelineEditing.canMute(eye,in:only),"no empty mute")
    var readonly = project
    readonly.layers[0].tags.append("animuse:linked:test")
    expect(!TimelineEditing.canMute(eye,in:readonly),"external reference refused")
    var bad = project
    bad.layers[0].anim.switchIndex.defaultValue = 8
    expect(!TimelineEditing.canMute(eye,in:bad),"unknown setup child refused")
    var smart = project
    var dial = Bone(name:"转盘")
    dial.anim.rotation.setKey(time:0,value:90)
    smart.bones = [dial]
    smart.smartBones = [SmartBone(name:"表情",boneID:dial.id,inputMin:0,inputMax:90,
        targets:[SmartBoneTarget(kind:.layerSwitch,targetID:sw.id,from:0,to:1)])]
    expect(Pose(project:smart,time:0.8).isVisible(shut),"smart driver reaches switch")
    try TimelineEditing.setMuted(true,for:eye,in:&smart)
    expect(Pose(project:smart,time:0.8).isVisible(open),"destination mute holds setup instead of driver")
    print("PASS T11 channels: \(checks-before) checks; switch + cel + source/destination, 11 labels, 240 poses/PSD states, action-only track, undo/redo and reopen.")
}
