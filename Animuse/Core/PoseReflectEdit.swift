import Foundation

/// Explicit correspondence. Reflect the actual solved pose in the root's
/// local frame, moving only the requested side(s). All keys are tentative
/// until re-evaluation proves they produce the requested world matrices.
enum PoseReflectEdit {
    struct Pair:Hashable {
        var first:UUID
        var second:UUID
    }
    enum Mode:String,CaseIterable,Identifiable {
        case swap,firstToSecond,secondToFirst
        var id:String {rawValue}
        var title:String {
            switch self {
            case .swap:return "互换"
            case .firstToSecond:return "左列 → 右列"
            case .secondToFirst:return "右列 → 左列"
            }
        }
    }
    enum Problem:LocalizedError {
        case mapping, timing, pose, shear, driven
        var errorDescription:String? {
            switch self {
            case .mapping:return "请配对同一骨架中可编辑的骨骼，且对应父骨相同或也配成一对。"
            case .timing:return "请选择片长内的有效帧。"
            case .pose:return "有骨骼无有效姿态、比例接近零或不在当前活动分支。"
            case .shear:return "镜像后需要现有 FK 轨不能表达的斜切或反射。"
            case .driven:return "此姿态被 IK、依赖或角度限位覆盖；为避免写入错误姿势，本次未改工程。"
            }
        }
    }

    @discardableResult
    static func apply(root:UUID,pairs:[Pair],mode:Mode,at t:Double,in project:inout Project)throws -> Int {
        guard t.isFinite,t>=0,t<project.duration,t<1_000_000 else {throw Problem.timing}
        let ids=pairs.flatMap {[$0.first,$0.second]}
        let names=Set(ids)
        let branch=Set(project.descendants(ofBone:root))
        let remote=Set(project.linkedSceneList.flatMap { $0.bones.values })
        guard (1...32).contains(pairs.count),ids.count==names.count,names.isSubset(of:branch),
              names.isDisjoint(with:remote),!remote.contains(root) else {throw Problem.mapping}
        let bones=Dictionary(project.bones.map {($0.id,$0)},uniquingKeysWith:{a,_ in a})
        var twins=[UUID:UUID]()
        for p in pairs {twins[p.first]=p.second;twins[p.second]=p.first}
        for pair in pairs {
            guard let a=bones[pair.first],let b=bones[pair.second],
                  !a.isIKTarget,!b.isIKTarget,
                  let ap=a.activeParentID(at:t),let bp=b.activeParentID(at:t),
                  ap==bp || twins[ap]==bp else {throw Problem.mapping}
        }

        let before=Pose(project:project,time:t)
        func invertible(_ m:AffineTransform)->Bool {
            m.array.allSatisfy{abs($0)<1e7} && abs(m.a*m.d-m.b*m.c)>1e-9
        }
        guard let worldRoot=before.boneWorld[root],let restRoot=before.boneRest[root],
              invertible(worldRoot),invertible(restRoot) else {throw Problem.pose}
        let reflection=AffineTransform.scale(-1,1)
        var wanted=[UUID:AffineTransform]()
        func pair(_ from:UUID,_ to:UUID)throws {
            guard let sw=before.boneWorld[from],let sr=before.boneRest[from],let tr=before.boneRest[to] else {throw Problem.pose}
            let sourceRest=restRoot.inverted * sr
            let sourcePose=worldRoot.inverted * sw
            let targetRest=restRoot.inverted * tr
            guard invertible(sourceRest),invertible(sourcePose),invertible(targetRest) else {throw Problem.pose}
            // Reflect the displacement from input rest in root-local space,
            // then apply it to the target bind rather than overwriting rest.
            let deformation=sourcePose*sourceRest.inverted
            let target=worldRoot*reflection*deformation*reflection*targetRest
            guard invertible(target) else {throw Problem.pose}
            wanted[to]=target
        }
        for p in pairs {
            if mode != .secondToFirst { try pair(p.first,p.second) }
            if mode != .firstToSecond { try pair(p.second,p.first) }
        }

        var draft=project
        for (id,target) in wanted {
            guard let b=bones[id],let i=draft.boneIndex(id),let parentID=b.activeParentID(at:t),
                  let parent=(wanted[parentID] ?? before.boneWorld[parentID]) else {throw Problem.pose}
            // When dynamic parenting exists, retain the exact active offset.
            let space=b.parentCut(at:t).map{parent * $0.offset} ?? parent
            guard invertible(space) else {throw Problem.pose}
            let local=space.inverted*target
            let x=hypot(local.a,local.b), y=(local.a*local.d-local.b*local.c)/x
            guard (1e-5...100).contains(x),(1e-5...100).contains(y) else {throw Problem.shear}
            let a=atan2(local.b,local.a)
            let expected=AffineTransform.rotation(radians:a)*AffineTransform.scale(x,y)
            guard zip(local.array.prefix(4),expected.array.prefix(4)).allSatisfy({
                abs($0.0-$0.1)<=1e-7*max(1,abs($0.0))
            }) else {throw Problem.shear}
            let d = target.translation - space.apply(b.head)
            let r = Angle.normalize(a-b.restAngle*Angle.deg2rad)/Angle.deg2rad
            guard [d.x,d.y,r].allSatisfy({abs($0)<1e7}) else {throw Problem.pose}
            IK.setChainKey(r,at:t,on:&draft.bones[i].anim.rotation)
            IK.setChainKey(d.x,at:t,on:&draft.bones[i].anim.x)
            IK.setChainKey(d.y,at:t,on:&draft.bones[i].anim.y)
            IK.setChainKey(x,at:t,on:&draft.bones[i].anim.scaleX)
            IK.setChainKey(y,at:t,on:&draft.bones[i].anim.scaleY)
        }
        let after=Pose(project:draft,time:t)
        guard wanted.allSatisfy({ id,target in
            guard let got=after.boneWorld[id] else {return false}
            return zip(got.array,target.array).allSatisfy{ abs($0.0-$0.1) <= 2e-6*max(1,abs($0.1)) }
        }) else {throw Problem.driven}
        project=draft
        return wanted.count
    }
}

extension PoseReflectEdit {
    /// Unlike the continuous rest-relative mode above, the isolated operation
    /// matches the two endpoints of the *solved* bone. The target's transverse
    /// scale, bind hierarchy and artwork stay its own. In particular there is
    /// no attempt to bake shear into a rotation channel.
    enum Axis: String, CaseIterable, Identifiable {
        case bindVertical, localX, localY
        var id: String { rawValue }
        var title: String {
            switch self {
            case .bindVertical: return "绑定竖轴"
            case .localX: return "根骨 X 轴"
            case .localY: return "根骨 Y 轴"
            }
        }

        // A factory character's hips point UP along their local X, while a
        // horizontal root points right. The bind vertical follows the body
        // through a turn without swapping the head and feet. Normalize the
        // projected tangent so a scaled or sheared parent cannot warp lengths.
        func reflection(center: AffineTransform, bind: AffineTransform) throws -> AffineTransform {
            let tangent: Vec2
            switch self {
            case .bindVertical:
                tangent = bind.inverted.apply(bind.translation + Vec2(0,1))
            case .localX: tangent = Vec2(1,0)
            case .localY: tangent = Vec2(0,1)
            }
            let v = center.apply(tangent) - center.translation
            let length = hypot(v.x,v.y)
            guard length.isFinite, length > 1e-9 else { throw Problem.pose }
            let basis = AffineTransform.translation(center.translation)
                * AffineTransform.rotation(radians:atan2(v.y,v.x))
            return basis * AffineTransform.scale(1,-1) * basis.inverted
        }
    }

    enum FrameProblem: LocalizedError {
        case ambiguous, hierarchy, guardKey, feedback

        var errorDescription: String? {
            switch self {
            case .ambiguous: return "无法唯一配对。请先选择一副骨架，或在「按配对镜像」中手动指定 1–32 对。"
            case .hierarchy: return "所选骨骼必须各不重复，且在当前帧都属于同一可编辑根骨。"
            case .guardKey: return "不能保留相邻帧。请检查静音、程序曲线、IK、智能骨和过近的子帧键。未修改工程。"
            case .feedback: return "所选骨骼使用实时跟随或会影响延迟姿势。请先烘焙或解除跟随。"
            }
        }
    }

    static func frame(at time: Double, in project: Project) throws -> Int {
        guard let count = project.frameClock.count(seconds:project.duration),
              time >= 0, time <= project.duration,
              let index = Int(exactly:floor(time * project.frameRate + 1e-7)) else { throw Problem.timing }
        return min(count - 1, index)
    }

    /// Match a single naming convention per bone, never the first duplicate.
    /// No mutation or truncation if there is an ambiguous pair.
    static func suggestedPairs(root: UUID, in project: Project, at time: Double) throws -> [Pair] {
        let active = project.parented(at:time)
        let ids = Set(active.descendants(ofBone:root))
        let candidates = active.orderedBones.filter { ids.contains($0.id) && !$0.isIKTarget }
        let grouped = Dictionary(grouping:candidates) { $0.name.lowercased() }
        let tags = [(".l",".r"),("_l","_r"),("-l","-r"),(" l"," r"),("_left","_right"),(".left",".right"),(" left"," right")]
        var pairs = [Pair]()
        for b in candidates {
            let key = b.name.lowercased()
            var options = Set<String>()
            if key.hasPrefix("左") { options.insert("右" + key.dropFirst()) }
            if key.hasPrefix("left") {
                options.insert("right" + key.dropFirst(4))
            }
            for (l,r) in tags where key.hasSuffix(l) { options.insert(key.dropLast(l.count) + r) }
            if key.contains("_l_") { options.insert(key.replacingOccurrences(of:"_l_",with:"_r_")) }
            if key.contains("_left_") { options.insert(key.replacingOccurrences(of:"_left_",with:"_right_")) }
            let matches = options.flatMap { grouped[$0] ?? [] }
            if matches.isEmpty { continue }
            guard grouped[key]?.count == 1, matches.count == 1 else { throw FrameProblem.ambiguous }
            pairs.append(Pair(first:b.id,second:matches[0].id))
        }
        guard pairs.count <= 32, Set(pairs.flatMap { [$0.first,$0.second] }).count == pairs.count*2 else {
            throw FrameProblem.ambiguous
        }
        return pairs
    }

    @discardableResult
    static func applyFrame(root: UUID, pairs: [Pair], mode: Mode, frame: Int, axis: Axis = .bindVertical, in project: inout Project) throws -> Int {
        let clock = project.frameClock
        guard let count = clock.count(seconds:project.duration), frame >= 0, frame < count else { throw Problem.timing }
        let t = clock.seconds(frame)
        guard t.isFinite, t < project.duration, t < 1_000_000 else { throw Problem.timing }
        guard (1...32).contains(pairs.count) else { throw FrameProblem.hierarchy }
        let selected = Set(pairs.flatMap { [$0.first,$0.second] })
        let indices = Dictionary(project.bones.indices.map { (project.bones[$0].id,$0) }, uniquingKeysWith:{ a,_ in a })
        guard indices.count == project.bones.count, !selected.contains(root), selected.count == 2*pairs.count,
              indices[root] != nil, selected.union([root]).allSatisfy({
                  TimelineEditing.canEdit(.bone($0,.rotation),in:project)
              }) else { throw FrameProblem.hierarchy }
        var donor = [UUID:UUID]()
        for pair in pairs {
            if mode != .secondToFirst { donor[pair.second] = pair.first }
            if mode != .firstToSecond { donor[pair.first] = pair.second }
        }
        let targets = Set(donor.keys)
        // Use current parents (not the bind tree), and order writes by the
        // number of edited ancestors. Intermediate, unselected bones can
        // have their own animated world offsets or an active parent cut.
        var groups = [Int:[UUID]]()
        for id in selected {
            guard let i = indices[id], !project.bones[i].isIKTarget,
                  project.bones[i].length > 1e-6 else { throw FrameProblem.hierarchy }
            var seen = Set<UUID>(), cursor = id, depth = 0
            while cursor != root {
                guard seen.insert(cursor).inserted, let j = indices[cursor],
                      let parent = project.bones[j].activeParentID(at:t) else { throw FrameProblem.hierarchy }
                cursor = parent
                if targets.contains(cursor) { depth += 1 }
            }
            if targets.contains(id) { groups[depth,default:[]].append(id) }
        }
        for b in project.bones {
            if let f = b.fkFollow, targets.contains(b.id) || !targets.isDisjoint(with:f.sources) {
                throw FrameProblem.feedback
            }
        }
        func usable(_ m: AffineTransform) -> Bool {
            m.array.allSatisfy { abs($0) < 1e7 } && abs(m.a*m.d - m.b*m.c) > 1e-9
        }
        let before = Pose(project:project,time:t)
        guard let center = before.boneWorld[root], usable(center),
              selected.allSatisfy({ before.boneWorld[$0].map(usable) == true }) else { throw Problem.pose }
        guard let bind = before.boneRest[root], usable(bind) else { throw Problem.pose }
        let plane = try axis.reflection(center:center,bind:bind)
        var draft = project
        let properties: [BoneProperty] = [.rotation,.x,.y,.scaleX]
        let rows = Set(targets.flatMap { id in properties.map { TimelineChannel.bone(id,$0) } })
        // Split the exact source curve on both sides, then at the edit.
        // Inserting an ordinary interpolating key alone changes other frames.
        let protectedTimes = [frame-1, frame+1].filter { $0 >= 0 && $0 < count }.map(clock.seconds)
        for time in protectedTimes + [t] {
            let frozen = TimelineEditing.freeze(.allBones,at:time,in:&draft,limitingBonesTo:rows)
            guard frozen.skipped == 0, frozen.selection.count == rows.count else { throw FrameProblem.guardKey }
            for id in targets {
                guard let i = indices[id], properties.allSatisfy({
                    draft.bones[i].anim[$0].key(at:time,tolerance:TimelineEditing.epsilon)?.time == time
                }) else { throw FrameProblem.guardKey }
            }
        }
        for depth in groups.keys.sorted() {
            let evaluated = Pose(project:draft,time:t)
            for id in groups[depth] ?? [] {
                guard let i = indices[id], let source = donor[id], let j = indices[source],
                      let parent = project.bones[i].activeParentID(at:t), let basis = evaluated.boneWorld[parent] else {
                    throw Problem.pose
                }
                let b = project.bones[i], original = project.bones[j]
                let space = b.parentCut(at:t).map { basis * $0.offset } ?? basis
                guard usable(space) else { throw Problem.pose }
                let head = plane.apply(before.boneHead(original)), tip = plane.apply(before.boneTail(original))
                let axis = space.inverted.apply(tip) - space.inverted.apply(head)
                let sign = b.anim.scaleX.value(at:t) < 0 ? -1.0 : 1.0
                let x = sign * hypot(axis.x,axis.y) / b.length
                let offset = head - space.apply(b.head)
                let angle = atan2(sign * axis.y,sign * axis.x) / Angle.deg2rad - b.restAngle
                let previous = b.anim.rotation.isEmpty ? 0 : b.anim.rotation.value(at:t)
                var turns = ((previous - angle) / 360).rounded()
                if let limit = b.constraints {
                    let low = ceil((min(limit.minDeg,limit.maxDeg)-angle-1e-8)/360)
                    let high = floor((max(limit.minDeg,limit.maxDeg)-angle+1e-8)/360)
                    guard low <= high else { throw Problem.driven }
                    turns = min(high,max(low,turns))
                }
                let rotation = angle + 360 * turns
                guard (1e-5...100).contains(abs(x)), [rotation,offset.x,offset.y].allSatisfy({ abs($0) < 1e7 })
                    else { throw Problem.pose }
                IK.setChainKey(rotation,at:t,on:&draft.bones[i].anim.rotation)
                IK.setChainKey(offset.x,at:t,on:&draft.bones[i].anim.x)
                IK.setChainKey(offset.y,at:t,on:&draft.bones[i].anim.y)
                IK.setChainKey(x,at:t,on:&draft.bones[i].anim.scaleX)
            }
        }
        let after = Pose(project:draft,time:t)
        guard after.boneWorld[root] == center else { throw Problem.driven }
        for id in selected {
            guard let i = indices[id], let j = indices[donor[id] ?? id], let result = after.boneWorld[id], usable(result)
                else { throw Problem.pose }
            let from = project.bones[j], to = project.bones[i]
            let mirror: AffineTransform = donor[id] == nil ? .identity : plane
            guard after.boneHead(to).distance(to:mirror.apply(before.boneHead(from))) < 1e-5,
                  after.boneTail(to).distance(to:mirror.apply(before.boneTail(from))) < 1e-5
                else { throw Problem.driven }
        }
        project = draft
        return targets.count
    }
}
