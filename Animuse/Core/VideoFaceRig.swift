import Foundation

extension VideoFace {
    /// A normalized bind template, not face recognition or an exact landmark
    /// mesh. The drawing is a centred, front-facing portrait cropped to its
    /// head. All controls remain ordinary editable project bones. No source
    /// face outline or image is copied into the rig.
    static func portrait(in base: Project, target: UUID, recording: FP.Recorder,
                         start: Double, name: String) throws -> FP.Draft {
        guard let portrait = base.layer(target), portrait.parentID == nil,
              portrait.kind == .image || (portrait.kind == .vector && portrait.art != nil),
              portrait.boundBoneIDs.isEmpty, portrait.warpCage == nil,
              !portrait.hasPointRig, !portrait.hasCurvers, !portrait.hasSmartShapes,
              !portrait.hasPointKeys, portrait.jointPatch == nil, portrait.meshStage == nil,
              portrait.pathFollow == nil, portrait.stageLane == nil, portrait.visible,
              (24...8192).contains(portrait.bounds.width), (24...8192).contains(portrait.bounds.height),
              !base.linkedSceneList.contains(where: { $0.layers.values.contains(target) }),
              base.bones.count <= 512-14, name.count <= 28, name.utf8.count <= 112,
              !base.bones.contains(where: { $0.name.hasPrefix(name + " · ") }) else { throw Issue.rig }
        let samples = recording.samples
        guard let last = samples.last, samples.count >= 3, last.time >= 0.1 else { throw Issue.insufficient }
        let b = portrait.bounds
        var p = base
        var cage = try WarpCage(bounds:b,columns:6,rows:8)
        let centre = b.center
        let pivot = Bone(name:name+" · 头部",head:centre,length:b.height*0.24,colorHex:"#67C9FF",tags:["face-rig:head"])
        p.bones.append(pivot)
        var route = FP.Route(source:.face)
        route.head = pivot.id
        _ = try FP.preflight(in:p,route:route,start:start,name:name)
        let placement = p.frameClock.seconds(Int((start*p.frameRate).rounded()))
        let frames = Int((last.time*p.frameRate).rounded())
        let duration = p.frameClock.seconds(frames)
        guard frames > 0, placement+duration <= max(p.duration,600) else { throw FP.Issue.timeline }
        p.duration = max(p.duration,placement+duration)
        var clip = ActionClip(name:name,duration:duration,bones:[:],layers:[:])
        func animate(_ bone:Bone,_ amount:(FP.Signal) -> Double) {
            var keys = BoneAnimation()
            // Measured timestamps are already on the source timeline. Keep
            // adjacent 120/240 Hz samples independent of the touch tolerance.
            keys.rotation.keys = samples.map { s in
                let frame = Int((s.time*p.frameRate).rounded())
                return Keyframe(time:p.frameClock.seconds(frame),value:amount(s.value),easing:.linear)
            }
            clip.bones[bone.id] = keys
        }
        animate(pivot) { $0.roll }
        func dial(_ title:String, _ i:Int,_ read:(FP.Signal)->Double) -> UUID {
            let head = Vec2(b.minX+b.width*(Double(i)+0.5)/5, b.maxY+b.height*0.06)
            let bone = Bone(name:name+" · "+title,head:head,length:min(b.width,b.height)*0.08,
                            colorHex:"#FFB751",tags:["face-rig:dial"])
            p.bones.append(bone)
            animate(bone) { read($0)*45 }
            return bone.id
        }
        let blink = dial("眨眼",0) { $0.blink }
        let jaw = dial("张口",1) { $0.jaw }
        let smile = dial("微笑",2) { $0.smile }
        let lookX = dial("视线横",3) { $0.horizontal }
        let lookY = dial("视线纵",4) { $0.vertical }
        // One rigid parent for every boundary vertex preserves the head's
        // outline during roll. The eight interior pins drive the actual mesh.
        cage.bones = Array(repeating:pivot.id,count:cage.rest.count)
        func pin(_ title:String,_ col:Int,_ row:Int) -> UUID {
            let slot = row*7+col
            let bone = Bone(name:name+" · "+title,parentID:pivot.id,head:cage.rest[slot]-centre,
                            length:0,colorHex:"#78DECE",tags:["face-rig:pin"])
            p.bones.append(bone)
            cage.bones[slot] = bone.id
            return bone.id
        }
        for col in [2,4] {
            let side = col == 2 ? "左" : "右"
            for row in [3,4] {
                let eye = pin(side+(row == 3 ? "上睑" : "下睑"),col,row)
                try p.setSmartChannel(target:eye,driver:blink,property:.boneY,angle:45,
                                      delta:b.height*(row == 3 ? 0.065 : -0.034))
                for sign in [-1.0,1.0] {
                    try p.setSmartChannel(target:eye,driver:lookX,property:.boneX,angle:45*sign,delta:b.width*0.022*sign)
                    try p.setSmartChannel(target:eye,driver:lookY,property:.boneY,angle:45*sign,delta:b.height*0.014*sign)
                }
            }
            let corner = pin(side+"嘴角",col,6)
            try p.setSmartChannel(target:corner,driver:smile,property:.boneX,angle:45,delta:b.width*(col == 2 ? -0.033 : 0.033))
            try p.setSmartChannel(target:corner,driver:smile,property:.boneY,angle:45,delta:-b.height*0.043)
        }
        let lip = pin("下唇",3,6)
        let chin = pin("下颌",3,7)
        try p.setSmartChannel(target:lip,driver:jaw,property:.boneY,angle:45,delta:b.height*0.074)
        try p.setSmartChannel(target:chin,driver:jaw,property:.boneY,angle:45,delta:b.height*0.047)
        try p.storeAction(clip)
        try p.linkAction(clipID:clip.id,name:name,start:placement,duration:duration)
        try p.installWarpCage(layerID:target,mesh:cage,at:placement)
        for (i,sample) in samples.enumerated() {
            try Task.checkCancellation()
            let t = placement + sample.time
            _ = try WarpCageField(cage,pose:Pose(project:p,time:t))
            if i > 0 {
                let midpoint = (t+placement+samples[i-1].time)*0.5
                _ = try WarpCageField(cage,pose:Pose(project:p,time:midpoint))
            }
        }
        try ProjectFile.validate(p)
        return FP.Draft(project:p,base:base,clipID:clip.id,start:placement,duration:duration,
                        frames:frames,keyCount:clip.bones.values.reduce(0){ $0+$1.rotation.keys.count },triggers:0)
    }
}
