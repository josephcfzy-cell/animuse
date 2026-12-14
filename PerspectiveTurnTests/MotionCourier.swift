import Foundation

/// The gait is solved by Animuse first. These five authored views then feed
/// six reviewed turns. No frame of the turn is hand-drawn or post-animated.
extension HarborRun {
    mutating func motionCourier() throws -> Project {
        manualStride = false
        p.name = "潮汐邮差 · 回望"
        p.canvasWidth = 640; p.canvasHeight = 360; p.fps = 24; p.duration = 5
        p.transparentBackground = false
        p.bones = [motion]
        landscape()
        try profile(1, 0)
        try profile(-1, 72)
        let right = poses[.right]!, left = poses[.left]!
        for body in [right,left] {
            let d = body == right ? 1.0 : -1.0
            let name = (d > 0 ? "右行" : "左行") + " · 远袖"
            let arm = Bone(name:name,parentID:body,head:Vec2(d,-36),length:43)
            p.bones.append(arm)
            pane(name,9,[
                poly("#153347",[-5,-41,7,-42,10,-16,22,-5,13,4,0,-7,-7,-26],0.38),
                poly("#1D525E",[0,-40,7,-38,8,-17,1,-12],0.33),
                oval("#192F41",19,-2,7,7),poly("#B68D54",[4,-6,11,-13,16,-9,9,-3])
            ],arm,d)
        }
        // Keep earphones separate: the left cup cannot sweep through the
        // pupil and change into the right cup while the helmet turns.
        for (id,prefix,d) in [(right,"右行",1.0),(left,"左行",-1.0)] {
            let index = p.layers.firstIndex { $0.name == prefix + " · 头盔" }!
            var shapes = p.layers[index].art!.shapes
            shapes.removeSubrange(7...10)
            let art = VectorArt(shapes:shapes)
            p.layers[index].art = art; p.layers[index].bounds = art.bounds
            pane(prefix + (d > 0 ? " · 近耳机" : " · 远耳机"),32,cup(-12),p.bone(id)!,d)
        }
        p.bones[p.boneIndex(left)!].anim.x.defaultValue = 192
        let front = motionFront()
        let group = try p.addRigSet(name:"邮差",roots:[right,front,left])
        try p.setRigFacing(group:group,root:right,facing:.right)
        try p.setRigFacing(group:group,root:left,facing:.left)
        try p.setRigFacing(group:group,root:front,facing:.front)
        try p.switchRig(id:group,rootID:left,at:3)
        let shadowIndex = p.layers.firstIndex { $0.name == "走位投影" }!
        for (f,x) in [(0,0),(48,192),(72,192),(120,0)] {
            p.layers[shadowIndex].anim.x.setKey(time:p.frameClock.seconds(f),value:Double(x),easing:.linear)
        }
        for heading in ["右行","左行"] {
            let d = heading == "右行" ? 1.0 : -1.0
            let f = d > 0 ? 0 : 72
            func id(_ suffix:String) -> UUID {
                p.bones.first { $0.name == heading + " · " + suffix }!.id
            }
            let report = try p.bakeGroundedGait(root:d > 0 ? right : left,
                nearShin:id("近腿 · 小腿"),farShin:id("远腿 · 小腿"),
                nearFoot:id("近腿 · 踝"),farFoot:id("远腿 · 踝"),
                first:f,last:f+48,distance:192*d,ankleY:289,steps:4,
                lift:d > 0 ? 14 : 16,bounce:d > 0 ? 3 : 4,overlap:0.2,
                nearArm:id("袖"),farArm:id("远袖"),swing:d > 0 ? 23 : 27)
            check(report.maxError < 1e-7 && report.doubleSupport == 13 && report.airborne == 0,
                  heading + " · 49 gait solves; no sliding contacts")
        }
        // Hold the solved entry pose before the returning walk starts;
        // otherwise its pre-roll guard describes a different neutral pose.
        for i in p.bones.indices where p.bones[i].name.hasPrefix("左行") {
            if p.bones[i].anim.rotation.keys.first?.time == 71.0/24 {
                p.bones[i].anim.rotation.keys.removeFirst()
            }
        }
        // Handedness changes at the turn. Map anatomical legs/arms rather
        // than swapping the two planted feet when the front view gives way.
        for i in p.layers.indices where p.layers[i].name.hasPrefix("左行 · ") {
            let n = p.layers[i].name
            if n.contains("近腿") { p.layers[i].name = n.replacingOccurrences(of:"近腿",with:"远腿") }
            if n.contains("远腿") { p.layers[i].name = n.replacingOccurrences(of:"远腿",with:"近腿") }
            if n.hasSuffix("远袖") { p.layers[i].name = "左行 · 手套" }
            if n.hasSuffix("手套") { p.layers[i].name = "左行 · 远袖" }
        }
        for (root, name, d) in [(right,"右望",1.0),(left,"左望",-1.0)] {
            let alternate = try p.duplicateRigAngle(rootID:root,name:name,groupName:"邮差",at:0)
            try p.removeRigSwitch(id:group,at:0)
            let variant = p.bone(alternate)!
            var open: Bone?, blink: Bone?
            for i in p.layers.indices where p.layers[i].name.hasPrefix(name + " · ") {
                let n = p.layers[i].name
                var shapes = [VectorShape]()
                if n.hasSuffix("头盔") { shapes = visor(false) }
                if n.hasSuffix("耳机") { shapes = cup(-23) }
                if n.hasSuffix("睁眼") {
                    open = p.bone(p.layers[i].boundBoneIDs.first)
                    shapes = [oval(signal,10,-77,4.7,7.6),oval(pearl,11,-80,1.7,2)]
                }
                if n.hasSuffix("眨眼") {
                    blink = p.bone(p.layers[i].boundBoneIDs.first)
                    shapes = [box(cream,5,-77,11,2)]
                }
                if shapes.isEmpty { continue }
                let art = VectorArt(shapes:shapes).transformed(by:.translation(home) * .scale(d,1))
                p.layers[i].art = art; p.layers[i].bounds = art.bounds; p.layers[i].pivot = art.bounds.center
            }
            pane(name + " · 远眼",33,[oval(signal,28,-78,2.4,5.1),oval(pearl,28,-80,1,1.4)],open!,d)
            pane(name + " · 远眼睑",33,[box(cream,25,-78,6,1.4)],blink!,d)
            pane(name + " · 盔灯",34,[oval("#FF61AC",-23,-76,2.7,2.7)],variant,d)
        }
        // The same four editable stems and four kinds of local synth voices
        // travel with the rig. Only the explicit print step writes a master.
        let stems: [(AudioArrangement.Score.Kind,Int,Int,Double,Double)] = [
            (.surf,78,56,0.52,-0.18),(.strings,120,57,0.76,0.1),
            (.felt,120,57,1.25,0),(.pulse,120,57,0.52,0)
        ]
        let clips = stems.map { kind,tempo,note,gain,pan -> AudioArrangement.Clip in
            let score = AudioArrangement.Score(kind:kind,bpm:tempo,root:note,frames:240000,duck:0)
            var clip = score.makeClip(start:0,gain:gain,pan:pan)
            clip.fadeOut = 0.49
            return clip
        }
        p.audioArrangement = AudioArrangement(clips:clips)
        try ProjectFile.validate(p)
        return p
    }

    /// Unlike a mirrored profile this frontal drawing has a wide face shield,
    /// centered hardware, two eyes and two independently layered sleeves.
    mutating func motionFront() -> UUID {
        var front = Bone(name:"正视",parentID:motion.id,length:24)
        front.anim.x.defaultValue = 192
        p.bones.append(front)
        for side in [-1.0,1.0] {
            let near = side > 0
            let name = "正视 · " + (near ? "近腿" : "远腿")
            let tone = near ? teal : "#1A4658"
            let z = near ? 20 : 10
            pane(name,z,[
                poly(tone,[1,-5,18,-7,24,24,22,40,6,40,2,22],0.26),
                poly("#175459",[14,0,19,1,24,34,19,39],0.21)
            ],front,side)
            pane(name + " · 裤脚",z+1,[
                oval(tone,15,36,9,8),poly(tone,[6,33,24,33,30,59,30,68,14,69,12,56],0.18),
                box("#72A398",13,55,16,5)
            ],front,side)
            pane(name + " · 鞋",z+2,[
                poly(shadow,[14,60,30,60,35,68,37,76,35,79,11,79],0.27),
                box("#F3B96D",11,76,26,3),box(cream,20,67,8,2)
            ],front,side)
            let arm = "正视 · " + (near ? "手套" : "远袖")
            pane(arm,28,[
                poly("#234557",[11,-44,23,-44,31,-26,34,-3,21,-2,17,-19,10,-32],0.3),
                poly(teal,[16,-41,22,-38,28,-14,21,-14,18,-28],0.32),
                oval("#172437",27,-3,7,8),box("#FAC467",21,-15,12,5)
            ],front,side)
        }
        pane("正视 · 风巾",1,[
            poly("#AD3A37",[0,-59,-24,-53,-45,-50,-53,-39,-65,-39,-60,-31,-37,-36,-17,-44,0,-50],0.34),
            poly("#F36C39",[-1,-56,-21,-62,-46,-60,-64,-55,-58,-50,-62,-43,-42,-46,-19,-51,0,-46],0.38),
            poly("#FFC166",[-15,-60,-36,-59,-58,-54,-52,-51,-38,-56],0.25)
        ],front)
        pane("正视 · 防风外套",26,[
            poly(indigo,[-17,-51,17,-51,24,-24,23,8,0,11,-23,8,-24,-24],0.31),
            poly("#224B5B",[-14,-44,14,-44,20,-24,19,3,0,7,-19,3,-20,-24],0.28),
            poly("#D5693A",[-19,-46,-24,-40,16,-4,21,-11,-14,-42,-15,-45],0.2),
            poly(ember,[-21,-25,5,-25,7,-2,-21,0,-23,-15],0.15),
            box("#853C35",-22,-16,28,4),box(gold,-11,-16,6,7),box(cream,-17,-22,12,4)
        ],front)
        pane("正视 · 头盔",31,visor(true),front)
        pane("正视 · 睁眼",33,[oval(signal,-13,-77,4.6,7.6),oval(pearl,-12,-80,1.7,2)],front)
        pane("正视 · 远眼",33,[oval(signal,13,-77,4.6,7.6),oval(pearl,14,-80,1.7,2)],front)
        pane("正视 · 近耳机",32,cup(-32),front)
        pane("正视 · 远耳机",32,cup(32),front)
        return front.id
    }

    func cup(_ x: Double) -> [VectorShape] {
        [oval(ember,x,-76,10,13),oval(cream,x,-76,7,10),oval(teal,x,-76,5,6),box(gold,x-2,-79,4,6)]
    }

    func visor(_ frontal: Bool) -> [VectorShape] {
        let dot = frontal ? 0.0 : 6.0
        return [
            oval(dark,0,-78,36,35),oval(ember,0,-81,34,32),
            oval(gold,0,-83,33,30),poly("#FFE48C",[-26,-99,-8,-112,17,-105,22,-99,-6,-101],0.44),
            poly("#C74F39",[-33,-83,-29,-98,-20,-65,-9,-53,-24,-58],0.32),
            frontal ? oval(shadow,0,-76,30,21) : poly(shadow,[-13,-94,21,-96,32,-87,35,-77,32,-64,14,-56,-7,-63,-18,-77],0.48),
            frontal ? poly("#336179",[-23,-86,3,-94,16,-89,-7,-86],0.4) : poly("#336179",[-12,-88,14,-94,26,-87,9,-87],0.4),
            poly("#F76D37",[-26,-62,-8,-55,23,-59,28,-48,6,-39,-24,-45],0.51),
            poly("#C13D35",[-26,-58,0,-49,24,-50,7,-43,-25,-47],0.36),
            poly(gold,[dot-7,-46,dot,-52,dot+7,-46,dot,-40]),oval(shadow,dot,-46,3,3)
        ]
    }
}

func printTurn(_ before: Project, folder: URL, name: String) throws {
    var source = before
    let mix = source.audioArrangement!
    let printed = try AudioMixEngine.render(mix,duration:source.duration) { _,_,_ in fatalError("file I/O forbidden") }
    let wav = folder.appendingPathComponent(name + ".wav")
    try printed.write(to:wav)
    let track = AudioTrack(fileName:wav.lastPathComponent,displayName:"潮汐",duration:printed.duration)
    try AudioMixEngine.publish(track,mix:mix,to:&source)
    let pack = folder.appendingPathComponent(name + ".animuse-pack")
    try ProjectPack.save(source,audioURL:wav,to:pack)
    let (p,audio,_) = try ProjectPack.load(Data(contentsOf:pack))
    let bytes = try Data(contentsOf:wav)
    check(p == source && audio == bytes && p.audioArrangement?.isPublished(in:p) == true &&
          printed.frames == 240000 && printed.peakBeforeLimit > 0.1 && printed.peakBeforeLimit < 1,
          name + " · 4 editable stems, 240000 stereo frames and published master round trip")
    let html = HTMExport.encode(project:p,audio:audio,audioMime:"audio/wav",options:.init(fps:p.fps))
    check(!html.isEmpty,name + " · HTML with native audio from reopened pack")
    try Data(html.utf8).write(to:folder.appendingPathComponent(name + ".html"))
}

func checkCourier(_ folder: URL) throws {
    var actor = HarborRun()
    let p = try actor.motionCourier()
    let input = folder.appendingPathComponent("Harbor-Input.animuse-pack")
    try ProjectPack.save(p,audioURL:nil,to:input)
    let reopened = try ProjectPack.load(Data(contentsOf:input)).0
    check(reopened == p,"unbaked five-view rig pack")
    let vm = AppModel()
    vm.project = reopened
    let pairs: [(String,String,Int,Double,Double)] = [
        ("右行","右望",12,-42,0.55),("右望","右行",24,42,0.45),
        ("右行","正视",48,-90,0.55),("正视","左行",60,-90,0.45),
        ("左行","左望",84,42,0.55),("左望","左行",96,-42,0.45)
    ]
    for (a,b,f,delta,cross) in pairs {
        let source = reopened.bones.first { $0.name == a }!.id
        let target = reopened.bones.first { $0.name == b }!.id
        try vm.createPerspectiveTurn(from:source,to:target,start:p.frameClock.seconds(f),end:p.frameClock.seconds(f+12),
                                     degrees:delta,crossing:cross,allowOcclusion:true,followMotion:true)
    }
    let q = vm.project, bridges = q.bones.filter { $0.tags.contains("turn:motion") }
    let surfaces = q.layers.filter { $0.tags.contains("turn:surface") }
    check(bridges.count == 6 && vm.revisions == 6 && bridges.allSatisfy { $0.anim.x.keys.count == 13 },
          "six independent manual operations with adjacent midpoint cuts")
    check(surfaces.allSatisfy { $0.pointAnimation?.keys.count == 13 } && q.audioArrangement == p.audioArrangement &&
        Array(q.bones.prefix(p.bones.count)) == p.bones && Array(q.layers.prefix(p.layers.count)) == p.layers,
        "editable source art, all original gait, timing, and music preserved")
    for f in 0..<120 where f < 48 || f >= 72 {
        let t = p.frameClock.seconds(f)
        let a = Pose(project:p,time:t), b = Pose(project:q,time:t)
        func position(_ pose:Pose, label:String) -> [Vec2] {
            let active = pose.project.layers.filter { $0.name.contains(label) && pose.isVisible($0) }
            guard active.count == 1,let item = active.first,let art = VectorPointPose(layer:item,pose:pose)?.canvas else {
                fatalError("bad branch at \(f) \(label) \(active.map(\.name))")
            }
            return PointEditing.points(in:art).map(\.position)
        }
        for part in ["近腿 · 鞋","远腿 · 鞋","手套","风巾"] {
            let before = position(a,label:part), after = position(b,label:part)
            guard before.count == after.count && zip(before,after).allSatisfy({ $0.distance(to:$1) < 1e-6 }) else {
                fatalError("lost gait at frame \(f) \(part)")
            }
        }
        let iris = q.layers.filter { $0.name.contains("睁眼") && b.isVisible($0) }
        let shouldBlink = (21...23).contains(f % 72)
        guard iris.count == (shouldBlink ? 0 : 1) else { fatalError("blink lost at frame \(f)") }
    }
    print("PASS 96 animated frames: both soles, glove and scarf match original paths within 1e-6 px; two nested blinks")
    print("PASS \(bridges.count) turns, \(surfaces.count) vector layers, \(surfaces.count * 13) editable shape keys")
    try printTurn(q,folder:folder,name:"Harbor-Turn")
}
