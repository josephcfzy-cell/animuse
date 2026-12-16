import Foundation

#if !RIG_REF_FIXTURE_ONLY
extension RigReferenceChecks {
    @MainActor static func discreteOverrideChecks(to dir:URL) throws {
        var (source,f) = try make()
        let clock = source.frameClock
        let act = source.actions!.firstIndex{$0.id == f.clip}!
        var switchAction = LayerAnimation()
        switchAction.x.keys = [linear(0,0),linear(clock.seconds(60),10),linear(1,0)]
        switchAction.switchIndex.keys = [linear(0,0),linear(clock.seconds(40),1),linear(clock.seconds(80),0)]
        source.actions![act].layers[f.sw] = switchAction
        source.layers[source.layerIndex(f.image)!].timelineBlock = .init(gates:[
            .init(time:clock.seconds(72),shown:false),.init(time:clock.seconds(113),shown:true)
        ])
        let vm = AppModel(); vm.project = source
        let a = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        let b = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        vm.mutate(label:"Place A",coalesce:0) { move(a,placeA,in:&$0) }
        vm.mutate(label:"Place B",coalesce:0) { move(b,placeB,in:&$0) }
        let before = vm.project
        func link(_ p:Project,_ wrapper:UUID) -> LinkedScene { p.liveRigReferences.first{$0.groupID == wrapper}! }
        let aa = link(before,a), bb = link(before,b)
        let aSwitch = aa.layers[f.sw]!, bSwitch = bb.layers[f.sw]!
        let aImage = aa.layers[f.image]!, bImage = bb.layers[f.image]!
        func visibility(_ edit:LinkedScenes.LiveRigVisibilityEdit, _ layer:UUID? = nil) throws {
            _ = try vm.editLocalReference(.rigVisibility(a,sourceLayer:layer ?? f.image,edit:edit),
                                          epoch:vm.documentEpoch,revision:vm.revision)
        }
        func drawing(_ edit:LinkedScenes.LiveRigDrawingEdit, _ layer:UUID? = nil) throws {
            _ = try vm.editLocalReference(.rigDrawing(a,sourceLayer:layer ?? f.sw,edit:edit),
                                          epoch:vm.documentEpoch,revision:vm.revision)
        }
        func pose(_ p:Project,_ frame:Int) -> Pose { Pose(project:p,time:clock.seconds(frame)) }
        let old = vm.revision, history = vm.history.undoStack.count
        rejects("foreign geometry not a drawing") { try drawing(.key(frame:5,sourceChild:f.arm)) }
        rejects("copied child UUID not an original drawing") { try drawing(.key(frame:5,sourceChild:aa.layers[f.shy]!)) }
        rejects("copied layer not a visibility source") { try visibility(.key(frame:10,visible:false),aImage) }
        rejects("wrong type switch owner") { try drawing(.key(frame:5,sourceChild:f.shy),f.image) }
        rejects("last+1 frame not authorable") { try visibility(.key(frame:240,visible:false)) }
        check(vm.project == before && vm.revision == old && vm.history.undoStack.count == history,
              "invalid steps do not commit any app state")

        try visibility(.key(frame:69,visible:false))
        try visibility(.key(frame:70,visible:true))
        try visibility(.key(frame:100,visible:false))
        try visibility(.key(frame:119,visible:true))
        try drawing(.key(frame:69,sourceChild:f.smile))
        try drawing(.key(frame:70,sourceChild:f.shy))
        try drawing(.key(frame:95,sourceChild:f.smile))
        let edited = vm.project, editedLink = link(edited,a)
        let v = editedLink.rigVisibilityChannelList[0], d = editedLink.rigDrawingChannelList[0]
        check(vm.revision == old+7 && vm.history.undoStack.count == history+7,"actual authoring one undo per step")
        check(v.keys.map(\.time) == [0,69,70,100,119].map(clock.seconds) &&
              d.keys.map(\.time) == [0,69,70,95].map(clock.seconds),"adjacent 120fps key identity and exact rational time")
        let inheritance = editedLink.actionPlayback!.clips.first{$0.id == f.clip}!.layers[aSwitch]!
        check(inheritance.switchIndex.isEmpty && !inheritance.x.isEmpty && before.actionList == edited.actionList,
              "only the selected instance's Switch axis filtered from Action")
        check(edited.layer(aImage)!.anim.opacity == before.layer(aImage)!.anim.opacity &&
              edited.layer(aImage)!.timelineBlock?.gates.count == 5,"true stage visibility gate, not an opacity key")
        for (frame,expectShow,expectSmile) in [(68,true,false),(69,false,true),(70,true,false),
                                              (90,true,false),(95,true,true),(100,false,true),
                                              (118,false,true),(119,true,true)] {
            let p = pose(edited,frame)
            let inherited = pose(before,frame)
            check(p.isVisible(edited.layer(aImage)!) == expectShow &&
                  p.activeChild[aSwitch] == aa.layers[expectSmile ? f.smile : f.shy],
                  "native gate and stable selection at \(frame)")
            check(p.activeChild[bSwitch] == inherited.activeChild[bSwitch] &&
                  p.isVisible(edited.layer(bImage)!) == inherited.isVisible(before.layer(bImage)!),
                  "B still uses untouched original channels")
        }

        try drawing(.deleteKey(d.keys[1].id))
        check(pose(vm.project,69).activeChild[aSwitch] == aa.layers[f.shy],"delete one Switch step")
        vm.undo(); check(vm.project == edited,"undo Switch deletion")
        try visibility(.followSource)
        check(link(vm.project,a).rigVisibilityChannelList.isEmpty &&
              pose(vm.project,90).isVisible(vm.project.layer(aImage)!) == false,
              "explicit reset returns to hidden source gate")
        vm.undo(); check(vm.project == edited,"undo visibility reset")
        try drawing(.followSource)
        check(link(vm.project,a).rigDrawingChannelList.isEmpty &&
              pose(vm.project,90).activeChild[aSwitch] == pose(before,90).activeChild[aSwitch],
              "explicit reset restores inherited action")
        vm.undo(); check(vm.project == edited,"undo drawing reset"); vm.redo(); vm.undo()
        check(vm.project == edited,"redo survives unrelated channel row")

        var probe = edited
        probe.layers[probe.layerIndex(f.image)!].visible = false
        probe.layers[probe.layerIndex(f.image)!].timelineBlock?.start = clock.seconds(20)
        probe.layers[probe.layerIndex(f.image)!].anim.opacity.setKey(time:0,value:0.45)
        probe.smartBones![0].targets.append(.init(kind:.layerSwitch,targetID:f.sw,from:0,to:0))
        try probe.refreshRigReferences()
        check(pose(probe,10).isVisible(probe.layer(aImage)!) == false &&
              abs(pose(probe,30).effectiveOpacity(probe.layer(aImage)!)-0.45) < 1e-6 &&
              !pose(probe,30).isVisible(probe.layer(bImage)!),
              "private eye supersedes original eye but not inherited start or opacity")
        check(pose(probe,120).activeChild[aSwitch] == aa.layers[f.smile] &&
              pose(probe,120).activeChild[bSwitch] == bb.layers[f.shy],
              "private draw defeats inherited Smart Switch driver only on A")
        let dial = probe.smartBoneList.first { $0.id == aa.smartBones[probe.smartBoneList[0].id] }!
        check(dial.targets.contains{$0.kind == .layerY} && !dial.targets.contains{$0.kind == .layerSwitch},
              "unrelated Smart Bone lane preserved")

        let rev = vm.revision
        vm.mutate(label:"Delete required drawing",coalesce:0) { $0.removeLayer(f.smile) }
        check(vm.revision == rev && vm.project == edited,"deleting a used original drawing is atomic refusal")
        vm.mutate(label:"Reorder source Switch and update media",coalesce:0) { p in
            p.layers[p.layerIndex(f.sw)!].childIDs.reverse()
            p.layers[p.layerIndex(f.shy)!].name = "Renamed gold drawing"
            p.assets[p.assets.firstIndex{$0.id == f.asset}!].pngBase64 = updatedPNG
        }
        let ordered = vm.project
        check(link(ordered,a).rigDrawingChannelList[0] == d &&
              pose(ordered,70).activeChild[aSwitch] == aa.layers[f.shy] &&
              ordered.layer(aSwitch)!.anim.switchIndex.value(at:clock.seconds(70)) == 1,
              "original IDs stay stable as child ordinals and names change")
        let archive = dir.appendingPathComponent("RigSteps.animuse-pack")
        try ProjectPack.save(ordered,audioURL:nil,to:archive)
        vm.project = try ProjectPack.load(Data(contentsOf:archive)).0
        check(vm.project == ordered,"archive roundtrip restores explicit steps and derived gates")
        func printFrames(_ name:String) throws {
            let folder = dir.appendingPathComponent(name,isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            let html = HTMExport.encode(project:vm.project,audio:nil,options:.init(fps:120,everySourceFrame:true))
            try Data(html.utf8).write(to:folder.appendingPathComponent("puppet.html"))
            for frame in [69,70,90,95,100,119] {
                try StandaloneSVG.encode(vm.project,time:clock.seconds(frame)).write(to:folder.appendingPathComponent("\(frame).svg"))
            }
        }
        try printFrames("stepsBefore")
        _ = try vm.editLocalReference(.releaseRig(a),epoch:vm.documentEpoch,revision:vm.revision)
        let detached = vm.project
        check(detached.layer(aImage)?.timelineBlock == ordered.layer(aImage)?.timelineBlock &&
              detached.layer(aSwitch)?.anim.switchIndex == ordered.layer(aSwitch)?.anim.switchIndex &&
              !detached.liveRigReadOnlyLayers.contains(aSwitch),"detach preserves independently editable native steps")
        try printFrames("stepsDetached")
        vm.mutate(label:"Change source after release",coalesce:0) { p in
            p.layers[p.layerIndex(f.sw)!].childIDs.reverse()
            p.assets[p.assets.firstIndex{$0.id == f.asset}!].pngBase64 = visiblePNG
            p.layers[p.layerIndex(f.image)!].timelineBlock = nil
        }
        try printFrames("stepsLater")
        vm.undo(); vm.undo(); check(vm.project == ordered,"one undo reattaches current settings")

        #if RIG_REF_RIPPLE
        let insertion = try vm.previewRipple(atFrame:66,frames:5)
        let spliced = insertion.output
        for frame in [63,68,69,70,90,95,100,119,130] {
            let expected = pose(ordered,frame)
            let changed = pose(spliced,frame >= 66 ? frame+5 : frame)
            check(expected.activeChild[aSwitch] == changed.activeChild[aSwitch] &&
                  expected.isVisible(ordered.layer(aImage)!) == changed.isVisible(spliced.layer(aImage)!),
                  "ripple keeps private stepped exposure at the source-mapped frame")
        }
        try vm.commitRipple(insertion,publishedMaster:nil)
        check(vm.project == spliced,"app commits reviewed step+ripple candidate")
        vm.undo(); check(vm.project == ordered,"undo ripple returns own stored step IDs")
        try steppedRigCuts(to:dir)
        #endif
    }

    #if RIG_REF_RIPPLE
    /// Run picture selection, a real alternate bone rig and compensated
    /// hand-off to a moving prop parent through the same project-time cuts.
    @MainActor private static func steppedRigCuts(to dir:URL) throws {
        var (p,f) = try make()
        let clock = p.frameClock
        let front = Bone(name:"Alternate front",head:Vec2(172,92),length:14)
        let side = Bone(name:"Alternate side",head:Vec2(176,92),length:14)
        var grip = Bone(name:"Moving grip",head:Vec2(131,106),length:17)
        grip.anim.x.keys = [linear(0,0),linear(clock.seconds(120),24),linear(clock.seconds(239),48)]
        p.bones += [front,side,grip]
        let badgeBox = Rect(minX:168,minY:79,maxX:186,maxY:89)
        var frontMark = vector("Front badge",badgeBox,"#F7A79F",parent:f.group,order:8)
        var sideMark = vector("Side badge",badgeBox,"#35B2FF",parent:f.group,order:9)
        frontMark.boundBoneIDs = [front.id]; sideMark.boundBoneIDs = [side.id]
        frontMark.bindingMode = .rigid; sideMark.bindingMode = .rigid
        p.layers += [frontMark,sideMark]
        p.layers[p.layerIndex(f.group)!].childIDs += [frontMark.id,sideMark.id]
        let rig = try p.addRigSet(name:"Turnaround",roots:[front.id,side.id])
        for (frame,root,parent) in [(69,side.id,grip.id),(70,front.id,f.body),(95,side.id,grip.id)] {
            try p.switchRig(id:rig,rootID:root,at:clock.seconds(frame))
            try IK.parentCut(boneID:f.wrist,parentID:parent,at:clock.seconds(frame),in:&p)
        }

        let vm = AppModel(); vm.project = p
        let a = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        let b = try vm.editLocalReference(.createRig(f.group),epoch:vm.documentEpoch,revision:vm.revision)
        vm.mutate(label:"Place A",coalesce:0) { move(a,placeA,in:&$0) }
        vm.mutate(label:"Place B",coalesce:0) { move(b,placeB,in:&$0) }
        for (frame,show,selected) in [(69,false,f.smile),(70,true,f.shy),(95,false,f.smile),(119,true,f.shy)] {
            _ = try vm.editLocalReference(.rigVisibility(a,sourceLayer:f.image,edit:.key(frame:frame,visible:show)),
                                          epoch:vm.documentEpoch,revision:vm.revision)
            _ = try vm.editLocalReference(.rigDrawing(a,sourceLayer:f.sw,edit:.key(frame:frame,sourceChild:selected)),
                                          epoch:vm.documentEpoch,revision:vm.revision)
        }
        let before = vm.project
        func link(_ q:Project,_ wrapper:UUID) -> LinkedScene { q.liveRigReferences.first{$0.groupID == wrapper}! }
        let aa = link(before,a), bb = link(before,b)
        let bones:[(UUID,LinkedScene?)] = [(f.wrist,nil),(aa.bones[f.wrist]!,aa),(bb.bones[f.wrist]!,bb)]
        let slots:[(UUID,UUID,UUID)] = [(f.image,f.sw,frontMark.id),
                                      (aa.layers[f.image]!,aa.layers[f.sw]!,aa.layers[frontMark.id]!),
                                      (bb.layers[f.image]!,bb.layers[f.sw]!,bb.layers[frontMark.id]!)]
        check(before.rigSetList.count == 3 && aa.rigs[rig] != nil && aa.bones[grip.id] != nil,
              "the alternate views and timed parent were actually remapped into both references")
        check(Pose(project:before,time:clock.seconds(69)).activeChild[aa.layers[f.sw]!] == aa.layers[f.smile] &&
              Pose(project:before,time:clock.seconds(69)).activeChild[bb.layers[f.sw]!] == bb.layers[f.shy],
              "private drawing differs from inherited sibling exactly at the source rig cut")
        for (at,amount,name,pictures) in [(69,5,"stepsRigInsert",[(69,69),(74,69),(75,70),(100,95)]),
                                          (68,-2,"stepsRigDelete",[(67,67),(68,70),(93,95)]),
                                          (92,-5,"stepsRigJoin",[(91,91),(92,97),(93,98)])] {
            let preview = try vm.previewRipple(atFrame:at,frames:amount)
            let repeated = try vm.previewRipple(atFrame:at,frames:amount)
            let q = preview.output
            check(q == repeated.output,"exact-key overlap generates deterministic private keys")
            check(q.actionList == before.actionList,"source action library does not get rewritten")
            func old(_ frame:Int) -> Int { frame < at ? frame : amount < 0 ? frame-amount : max(at,frame-amount) }
            for f in Set([0,67,68,69,70,73,74,75,91,92,93,94,95,96,97,114,119,124,179] + pictures.map(\.0)).sorted() {
                let t = clock.seconds(f), original = clock.seconds(old(f))
                let source = Pose(project:before,time:original), result = Pose(project:q,time:t)
                for (badge,sw,angle) in slots {
                    check(source.isVisible(before.layer(badge)!) == result.isVisible(q.layer(badge)!) &&
                          source.activeChild[sw] == result.activeChild[sw] &&
                          source.isVisible(before.layer(angle)!) == result.isVisible(q.layer(angle)!),
                          "ripple remaps gate, Switch and active geometry together at \(name)/\(f)")
                }
                for (bone,mapper) in bones {
                    let rigID = mapper?.rigs[rig] ?? rig
                    check(before.rigSetList.first{$0.id == rigID}!.activeRoot(at:original) ==
                          q.rigSetList.first{$0.id == rigID}!.activeRoot(at:t),"alternate choice remains in its own namespace")
                    check(before.bone(bone)!.activeParentID(at:original) == q.bone(bone)!.activeParentID(at:t),
                          "parent link is remapped at the same frame")
                    let prior = source.boneWorld[bone]!, after = result.boneWorld[bone]!
                    for sample in [Vec2.zero,Vec2(10,0),Vec2(0,10)] {
                        check(prior.apply(sample).distance(to:after.apply(sample)) < 1e-6,
                              "timed parent basis preserved in source and both copies")
                    }
                }
            }
            let sourceRig = before.rigSetList.first{$0.id == rig}!
            let afterRig = q.rigSetList.first{$0.id == rig}!
            let privateBefore = aa.rigDrawingChannelList[0].keys
            let privateAfter = link(q,a).rigDrawingChannelList[0].keys
            if at == 69 {
                check(privateAfter.first{$0.id == privateBefore[1].id}?.time == clock.seconds(74),
                      "original key survives parked insertion under its original UUID")
                check(privateAfter.first{$0.time == clock.seconds(69)}?.id != privateBefore[1].id &&
                      afterRig.switches.first?.id == sourceRig.switches[0].id,"only private exposure gets a bridge key")
            }
            if at == 68 {
                check(privateAfter.first{$0.time == clock.seconds(68)}?.id == privateBefore[2].id &&
                      !privateAfter.contains{$0.id == privateBefore[1].id} &&
                      afterRig.switches.first?.id == sourceRig.switches[1].id,"right boundary survives deletion collision")
            }
            if at == 92 {
                check(privateAfter.first{$0.time == clock.seconds(92)}?.id == privateBefore[3].id &&
                      afterRig.switches.last?.id == sourceRig.switches[2].id,"removed middle cut becomes the held join value")
            }
            try vm.commitRipple(preview,publishedMaster:nil)
            let pack = dir.appendingPathComponent(name+".animuse-pack")
            try ProjectPack.save(vm.project,audioURL:nil,to:pack)
            let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
            check(reopened == q,"live rig + two independent stepped channels reopen exactly")
            let output = dir.appendingPathComponent(name,isDirectory:true)
            try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
            for (new,previous) in pictures {
                try StandaloneSVG.encode(before,time:clock.seconds(previous)).write(to:output.appendingPathComponent("old-\(new).svg"))
                try StandaloneSVG.encode(reopened,time:clock.seconds(new)).write(to:output.appendingPathComponent("new-\(new).svg"))
            }
            vm.undo(); check(vm.project == before,"native undo restores timed rig and instance-private keys")
        }
    }
    #endif
}
#endif
