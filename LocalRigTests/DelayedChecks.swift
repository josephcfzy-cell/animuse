import Foundation

func runDelayChecks(_ dir:URL) throws {
    let base=DelayFixture.make(), b=base.bones, f=b[3].id
    var p=base
    for edit in DelayFixture.edits(base) { try FKFollowEdit.apply(edit,in:&p) }
    let authored=p
    check((0...24).allSatisfy { DelayFixture.matches(p,at:$0) } && p.bones[3].anim==b[3].anim,"R16 five live inputs, 25 transforms plus clamped pre/post-roll; follower keys untouched")
    let json=try JSONEncoder().encode(p)
    let reopened=try ProjectFile.decode(json)
    check(reopened==p,"R16 all channels restore from document")
    try json.write(to:dir.appendingPathComponent("FK14.animuse"))
    try HTMExport.encode(project:reopened,audio:nil,options:.init(fps:24)).write(to:dir.appendingPathComponent("FK14.html"),atomically:true,encoding:.utf8)
    let legacy=Data("{\"source\":\"\(b[1].id)\",\"frames\":-2,\"mix\":0.5}".utf8)
    let older=try JSONDecoder().decode(FKFollowSpec.self,from:legacy)
    let fields=try JSONSerialization.jsonObject(with:JSONEncoder().encode(older)) as! [String:Any]
    check(older.rotation==p.bones[3].fkFollow?.rotation && older.scale==nil && older.position==nil &&
          Set(fields.keys)==["source","frames","mix"],"R16 legacy rotation-only wire unchanged")
    p.bones[0].anim.x.setKey(time:1,value:48,easing:.linear)
    let pose=Pose(project:p,time:1)
    check(abs(pose.boneWorld[f]!.apply(.zero).x-132.5)<1e-7 && pose.project==p && p.bones[3]==authored.bones[3],"R16 source retiming changes actual pose, not follower data")
    p=authored
    try FKFollowEdit.apply(.clear(follower:f,group:.rotation),in:&p)
    let onlyXY=try ProjectFile.decode(JSONEncoder().encode(p))
    check(onlyXY==p && p.bones[3].fkFollow?.rotation==nil && p.bones[3].fkFollow?.scale != nil &&
          p.bones[3].fkFollow?.position != nil && Pose(project:p,time:1).dialRotations[f]==6,"R16 selective release restores manual rotation, no implicit rotation driver")
    try FKFollowEdit.apply(.clear(follower:f),in:&p)
    check(p==base,"R16 release all restores authored document exactly")
    try FKFollowEdit.apply(.set(follower:f,source:b[0].id,frames:0,mix:1,group:.all),in:&p)
    let common=p.bones[3].fkFollow!
    check(common.sources.count==3 && Set(common.sources)==[b[0].id],"R16 common settings for all three groups")
    p=authored
    p.removeBone(b[0].id)
    check(p.bone(f)?.fkFollow?.position==nil && p.bone(f)?.fkFollow?.sources==[b[1].id,b[2].id],"R16 driver deletion only removes dependent group")
    try ProjectFile.validate(p)
    let copied=Clipboard.copyBones(f,from:authored)
    var pasted=Project(name:"Paste")
    let ids=Clipboard.paste(copied,into:&pasted,boneOffset:.zero)
    try ProjectFile.validate(pasted)
    check(ids.count==4 && Set(pasted.bone(ids[0])!.fkFollow!.sources)==Set(ids.dropFirst()) &&
          Set(ids).isDisjoint(with:b.map(\.id)),"R16 clipboard includes and remaps all three sources")
    var angles=authored
    for i in 0...2 { angles.bones[i].parentID=f }
    let root=try angles.duplicateRigAngle(rootID:f,name:"侧面",groupName:"风铃转台",at:0)
    check(Set(angles.bone(root)!.fkFollow!.sources)==Set(angles.descendants(ofBone:root)),"R16 rig-angle duplicate follows new child drivers only")
    var host=Project(name:"Host")
    let link=try LinkedScenes.attach(source:authored,sourceID:"lag",sourceLayerID:authored.layers[0].id,hostID:"host",to:&host)
    let map=host.linkedSceneList[0].bones
    let hostID=map[f]!
    check(map.count==4 && host.bone(hostID)?.fkFollow?.sources==[map[b[1].id]!,map[b[0].id]!,map[b[2].id]!],"R16 single-layer reference includes all three drivers")
    try LinkedScenes.refresh(link,source:p,hostID:"host",in:&host)
    check(host.bone(hostID)?.fkFollow?.position==nil && host.bone(hostID)?.fkFollow?.scale != nil,"R16 linked source refresh preserves remaining live channels")
    let rejection:[FKFollowEdit.Edit]=[
        .set(follower:b[0].id,source:f,frames:0,mix:1,group:.scale),
        .set(follower:f,source:f,frames:0,mix:1,group:.position),
        .set(follower:f,source:UUID(),frames:0,mix:1,group:.all),
        .set(follower:f,source:b[1].id,frames:-49,mix:0.5,group:.position),
        .set(follower:f,source:b[2].id,frames:97,mix:1,group:.scale),
        .set(follower:f,source:b[0].id,frames:0,mix:.nan,group:.all),
        .set(follower:f,source:b[0].id,frames:0,mix:0,group:.all)]
    for edit in rejection {
        var draft=authored
        do { try FKFollowEdit.apply(edit,in:&draft);fatalError("R16 invalid edit accepted") }
        catch { precondition(draft==authored) }
    }
    for value:FKFollowSpec? in [FKFollowSpec(),FKFollowSpec(source:UUID(),frames:0,mix:1),FKFollowSpec(source:f,frames:0,mix:1)] {
        var malformed=authored;malformed.bones[3].fkFollow=value
        let data=try JSONEncoder().encode(malformed)
        precondition((try? ProjectFile.decode(data))==nil)
    }
    check(true,"R16 atomic rejection of 7 invalid edits and 3 bad imports, including cross-group feedback")
    var chain=Project(name:"Echo")
    chain.bones=(0...17).map { Bone(name:"B\($0)",head:.zero,length:1) }
    chain.fps=24; chain.duration=1
    chain.bones[0].anim.x=b[0].anim.x
    for k in 1...16 {
        try FKFollowEdit.apply(.set(follower:chain.bones[k].id,source:chain.bones[k-1].id,frames:1,mix:1,group:.all),in:&chain)
    }
    let world=Pose(project:chain,time:1).boneWorld[chain.bones[16].id]!.apply(.zero)
    let longest=chain
    do {
        try FKFollowEdit.apply(.set(follower:chain.bones[17].id,source:chain.bones[16].id,frames:1,mix:1,group:.scale),in:&chain)
        fatalError("R16 overlong chain")
    } catch { check(longest==chain && abs(world.x-32)<1e-8,"R16 16-edge shared chain works, longest-path overflow rejected") }
    var gridTests=0
    for (num,den) in [(24,1),(24000,1001),(30000,1001)] {
        var timing=base
        timing.duration=4
        try timing.setFrameRate(numerator:num,denominator:den)
        let clock=timing.frameClock
        let keys=(0..<48).map { Keyframe(time:clock.seconds($0),value:Double($0),easing:.linear) }
        timing.bones[0].anim.x=Track(defaultValue:0,isDiscrete:true,keys:keys)
        for delay in [-48,-2,0,1,7,96] {
            try FKFollowEdit.apply(.set(follower:f,source:b[0].id,frames:delay,mix:1,group:.position),in:&timing)
            for frame in 0..<72 {
                let head=Pose(project:timing,time:clock.seconds(frame)).boneWorld[f]!.apply(.zero)
                precondition(abs(head.x-100-Double(min(47,max(0,frame-delay))))<1e-7,"R16 held key off-by-one \(num)/\(den) frame \(frame) delay \(delay)")
                gridTests+=1
            }
        }
    }
    check(gridTests==1296,"R16 1296 held samples correct at 24, 24000/1001 and 30000/1001 fps")
}
