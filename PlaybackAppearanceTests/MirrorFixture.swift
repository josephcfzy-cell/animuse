import Foundation

/// An independent asymmetric fixture. The two wrist heads, rest angles,
/// parents, animated lengths, transverse scales and easing curves differ.
enum MirrorFixture {
    static func make() -> Project {
        var p = Project(name:"R24 · 指尖的镜子")
        p.canvasWidth = 320; p.canvasHeight = 180; p.duration = 2; p.fps = 24; p.transparentBackground = true
        var center = Bone(name:"胸",head:Vec2(160,90),length:22)
        center.anim.x.keys = [Keyframe(time:0,value:3),Keyframe(time:1,value:11)]
        center.anim.rotation.keys = [Keyframe(time:0,value:0),Keyframe(time:1,value:24)]
        var a = Bone(name:"支架甲",parentID:center.id,head:Vec2(-31,-9),length:28,restAngle:180)
        var b = Bone(name:"支架乙",parentID:center.id,head:Vec2(22,7),length:34)
        a.anim.rotation.setKey(time:0,value:31)
        b.anim.rotation.setKey(time:0,value:5)
        a.anim.scaleY.setKey(time:0,value:0.69)
        b.anim.scaleY.setKey(time:0,value:1.2)
        var left = Bone(name:"左腕",parentID:a.id,head:Vec2(28,0),length:21)
        var right = Bone(name:"右腕",parentID:b.id,head:Vec2(34,0),length:36)
        left.anim.rotation.keys = [Keyframe(time:0,value:-28,easing:.bezier,cp1:Vec2(0.19,0.72),cp2:Vec2(0.65,0.94)),
                                   Keyframe(time:2,value:12)]
        right.anim.rotation.keys = [Keyframe(time:0,value:24,easing:.easeInOut),Keyframe(time:2,value:-36)]
        left.anim.x.keys = [Keyframe(time:0,value:-2,easing:.segmentStep),Keyframe(time:1,value:2)]
        right.anim.y.keys = [Keyframe(time:0,value:2,easing:.easeOut),Keyframe(time:1.5,value:-3)]
        right.anim.scaleX.keys = [Keyframe(time:0,value:1.12,easing:.easeIn),Keyframe(time:1.8,value:0.74)]
        left.anim.scaleY.setKey(time:0,value:1.2)
        right.anim.scaleY.setKey(time:0,value:0.87)
        p.bones = [center,a,b,left,right]
        func marker(_ point: Vec2, _ hex: String, _ joint: Bone) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:hex,commands:Shapes.circle(center:point,r:7))])
            var mark = Layer(name:joint.name+"标记",kind:.vector,art:art,bounds:art.bounds)
            mark.boundBoneIDs = [joint.id]; mark.bindingMode = .rigid
            return mark
        }
        p.layers = [marker(Vec2(80,81),"#FF7235",left),marker(Vec2(252,97),"#34AEA1",right)]
        return p
    }

    static func pair(_ p: Project) -> PoseReflectEdit.Pair { .init(first:p.bones[3].id,second:p.bones[4].id) }
    static func verify(_ before: Project, _ after: Project, frame: Int, mode: PoseReflectEdit.Mode = .swap) -> Bool {
        guard before.bones.count == after.bones.count, before.layers == after.layers,
              before.bones.prefix(3) == after.bones.prefix(3),
              let count = before.frameClock.count(seconds:before.duration) else { return false }
        for i in 0..<count {
            let time = before.frameClock.seconds(i)
            let a = Pose(project:before,time:time), b = Pose(project:after,time:time)
            let center = a.boneHead(before.bones[0])
            let normal = Vec2(cos(a.boneWorldAngle(before.bones[0])),sin(a.boneWorldAngle(before.bones[0])))
            func reflected(_ p: Vec2) -> Vec2 {
                let v = p - center
                return p - normal * (2 * (v.x*normal.x + v.y*normal.y))
            }
            for side in [3,4] {
                let dst = before.bones[side], src = before.bones[7-side]
                let change = i == frame && (side == 3 ? mode != .firstToSecond : mode != .secondToFirst)
                let head = change ? reflected(a.boneHead(src)) : a.boneHead(dst)
                let tail = change ? reflected(a.boneTail(src)) : a.boneTail(dst)
                if b.boneHead(dst).distance(to:head) > 1e-5 || b.boneTail(dst).distance(to:tail) > 1e-5 { return false }
                if !change {
                    guard let x = a.boneWorld[dst.id], let y = b.boneWorld[dst.id],
                          zip(x.array,y.array).allSatisfy({ abs($0.0 - $0.1) < 1e-6 }) else { return false }
                }
            }
        }
        return true
    }

    static func exercise(_ check: (Bool,String) -> Void) throws {
        let base = make(), root = base.bones[0].id
        for clock in [(24,1),(24_000,1001),(60_000,1001)] {
            var original = base
            try original.setFrameRate(numerator:clock.0,denominator:clock.1)
            let last = original.frameClock.count(seconds:original.duration)! - 1
            for frame in [0,12,last] {
                for mode in PoseReflectEdit.Mode.allCases {
                    var result = original
                    let edited = try PoseReflectEdit.applyFrame(root:root,pairs:[pair(base)],mode:mode,frame:frame,in:&result)
                    let reopened = try ProjectFile.decode(JSONEncoder().encode(result))
                    check(edited == (mode == .swap ? 2 : 1) && reopened == result &&
                          verify(original,reopened,frame:frame,mode:mode),
                          "R24 original and reopened all frames \(frame)/\(last) \(clock) \(mode)")
                    check(reopened.bones[3].anim.scaleY == original.bones[3].anim.scaleY &&
                          reopened.bones[4].anim.scaleY == original.bones[4].anim.scaleY,"R24 thickness tracks preserved")
                    if mode == .swap {
                        try PoseReflectEdit.applyFrame(root:root,pairs:[pair(base)],mode:.swap,frame:frame,in:&result)
                        check(verify(original,result,frame:-1),"R24 double swap returns every original matrix")
                    }
                }
            }
        }
        var cut = base
        cut.bones[4].parentCuts = [.init(time:0.25,parentID:root,offset:.translation(Vec2(24,17)))]
        let previous = cut
        try PoseReflectEdit.applyFrame(root:root,pairs:[pair(base)],mode:.swap,frame:12,in:&cut)
        check(verify(previous,cut,frame:12) && cut.bones[4].parentCuts == previous.bones[4].parentCuts,
              "R24 active parent offset, no rebind")
        var keyed = base
        var authored = Keyframe(time:0.5,value:710,easing:.easeOut)
        authored.editorialLabel = .green
        keyed.bones[3].anim.rotation.keys.insert(authored,at:1)
        keyed.bones[3].constraints = AngleConstraint(minDeg:520,maxDeg:890)
        let prior = keyed
        try PoseReflectEdit.applyFrame(root:root,pairs:[pair(base)],mode:.secondToFirst,frame:12,in:&keyed)
        let kept = keyed.bones[3].anim.rotation.keys.first { $0.id == authored.id }
        check(kept?.editorialLabel == .green && abs((kept?.value ?? 0)-710) <= 180 && verify(prior,keyed,frame:12,mode:.secondToFirst),
              "R24 keep labeled key, rotation winding and legal equivalent angle")
        for preset in CharacterSpec.Preset.allCases {
            let actor = CharacterFactory.make(CharacterSpec(preset:preset,scale:0.3,position:Vec2(160,98)))
            var rig = base; rig.bones = actor.bones; rig.layers = actor.layers
            rig.bones[3].anim.rotation.setKey(time:0,value:-19)
            let before = Pose(project:rig,time:0.5)
            let pairs = try PoseReflectEdit.suggestedPairs(root:rig.bones[0].id,in:rig,at:0.5)
            let changed = try PoseReflectEdit.applyFrame(root:rig.bones[0].id,pairs:Array(pairs.reversed()),mode:.swap,frame:12,in:&rig)
            let after = Pose(project:rig,time:0.5)
            check(changed == 8 && pairs.allSatisfy { pair in
                guard let first = rig.bone(pair.first), let second = rig.bone(pair.second) else { return false }
                let tip = before.boneTail(first)
                return after.boneTail(second).distance(to:Vec2(320-tip.x,tip.y)) < 1e-5
            },"R24 factory upright \(preset) hands stay above feet; child-first pairs")
        }
        for failure in 0..<10 {
            var p = base, pairs = [pair(base)], frame = 12
            switch failure {
            case 0: pairs += pairs
            case 1: frame = 48
            case 2: p.bones[4].constraints = AngleConstraint(minDeg:0,maxDeg:0)
            case 3: p.bones[3].anim.x.muted = true
            case 4: p.bones[4].tags.append("animuse:linked:fixture")
            case 5: p.bones[1].anim.scaleX.setKey(time:0,value:0)
            case 6: p.bones[2].fkFollow = FKFollowSpec(source:p.bones[3].id,frames:1,mix:0.5)
            case 7: p.bones[3].parentID = nil
            case 8: p.bones[4].anim.x.keys = [Keyframe(time:p.frameClock.seconds(11) + 1e-10,value:0)]
            default: p.bones[3].isIKTarget = true
            }
            let snapshot = p
            do {
                try PoseReflectEdit.applyFrame(root:root,pairs:pairs,mode:.swap,frame:frame,in:&p)
                check(false,"R24 accepted invalid edit \(failure)")
            } catch { check(snapshot == p,"R24 atomic rejection \(failure)") }
        }
    }
}
