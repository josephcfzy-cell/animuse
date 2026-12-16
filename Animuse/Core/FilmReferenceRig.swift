import Foundation

/// Evidence from a LOCAL, intentionally selected reference image. No detector
/// state, pixels, inferred landmarks or identifiers are sent to a planner.
/// Only the resulting native layer, skeleton and skin weights are saved.
enum FilmReferenceRig {
    static let tag = "animuse:film-reference:"
    static let flat = tag + "flat"
    private static let right = tag + "right", left = tag + "left"

    enum Joint: String, CaseIterable {
        case nose, leftEar, rightEar, neck
        case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
        case leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle
    }
    struct Point {
        let x:Double       // Normalized image coordinates; top left is (0,0).
        let y:Double
        let confidence:Double
    }
    struct Limb {
        let upper:Vec2, hinge:Vec2, end:Vec2
    }
    struct Plan {
        let width:Int, height:Int
        let facing:Double
        let hips:Vec2, neck:Vec2, nose:Vec2
        let legs:[Limb]
        let soles:[Vec2]
        let arms:[Limb]
    }

    /// Distinguishing a turned head from a sideways body is essential.
    /// Require one cut-out, a strong profile and two well-separated visible
    /// soles. A frontal, cropped, overlapping or ambiguous subject stays flat.
    static func plan(mask:ImageMask,points:[Joint:Point],faceYaw:Double) -> Plan? {
        let w = mask.width, h = mask.height
        guard (24...160).contains(w), (32...160).contains(h), mask.alpha.count == w*h,
              (0.75...1.62).contains(abs(faceYaw)),
              let silhouette = MaskAnalyzer.analyze(mask) else { return nil }
        let components = MaskAnalyzer.components(mask,minArea:max(12,w*h/100))
        let opaque = mask.alpha.filter { $0 > 40 }.count
        guard components.count == 1, opaque >= w*h/12, opaque <= w*h*3/4,
              components[0].alpha.filter({ $0 > 40 }).count >= Int(Double(opaque)*0.97),
              silhouette.limbs.filter({ !$0.isArm }).count == 2 else { return nil }
        let H = silhouette.bounds.height
        guard H >= 30 else { return nil }

        func point(_ key:Joint,_ minConfidence:Double = 0.53) -> Vec2? {
            guard let value = points[key], (minConfidence...1).contains(value.confidence),
                  (0...1).contains(value.x), (0...1).contains(value.y) else { return nil }
            let p = Vec2(value.x*Double(w),value.y*Double(h))
            let x = Int(p.x.rounded()), y = Int(p.y.rounded()), r = max(2, Int(H*0.035))
            for q in (y-r)...(y+r) {
                for k in (x-r)...(x+r) where mask[k,q] { return p }
            }
            return nil
        }
        guard let nose = point(.nose,0.57), let neck = point(.neck),
              let leftShoulder = point(.leftShoulder), let rightShoulder = point(.rightShoulder),
              let leftHip = point(.leftHip), let rightHip = point(.rightHip),
              let leftKnee = point(.leftKnee), let rightKnee = point(.rightKnee),
              let leftAnkle = point(.leftAnkle), let rightAnkle = point(.rightAnkle)
        else { return nil }
        let hips = (leftHip+rightHip)*0.5
        guard abs(leftShoulder.x-rightShoulder.x) < H*0.15, abs(leftHip.x-rightHip.x) < H*0.13,
              H*0.16 < hips.y-neck.y, hips.y-neck.y < H*0.46,
              abs(hips.x-neck.x) < H*0.16, nose.y < neck.y-H*0.02,
              neck.y < silhouette.bounds.minY + H*0.37 else { return nil }

        // Use ear->nose geometry for sign; yaw validates the near-side view
        // without depending on the API's convention for which way is positive.
        let ears = [Joint.leftEar,.rightEar].compactMap { point($0,0.53) }
        guard let ear = ears.first, abs(nose.x-ear.x) > H*0.035, abs(nose.y-ear.y) < H*0.12 else { return nil }
        let facing = nose.x > ear.x ? 1.0 : -1.0
        guard ears.allSatisfy({ (nose.x-$0.x)*facing > H*0.021 }) else { return nil }

        let legs:[Limb] = [.init(upper:leftHip,hinge:leftKnee,end:leftAnkle),.init(upper:rightHip,hinge:rightKnee,end:rightAnkle)]
            .sorted { $0.end.x < $1.end.x }
        guard let a = legs.first, let b = legs.last,
              b.end.x-a.end.x >= H*0.083, abs(b.end.y-a.end.y) <= H*0.105,
              a.hinge.x < b.hinge.x-H*0.035,
              legs.allSatisfy({ leg in
                  let a = leg.upper.distance(to:leg.hinge), b = leg.hinge.distance(to:leg.end)
                  return (H*0.115...H*0.34).contains(a) && (H*0.105...H*0.34).contains(b) &&
                      leg.hinge.y > leg.upper.y+H*0.10 && leg.end.y > leg.hinge.y+H*0.08 &&
                      leg.end.y > silhouette.bounds.minY+H*0.76
              }) else { return nil }

        // Find the actual contact under each ankle in its half of the matte.
        // Do not infer feet from a crop edge with no visible sole.
        let split = (a.end.x+b.end.x)*0.5
        var soles = [Vec2]()
        for (i,l) in legs.enumerated() {
            let half = H*0.12
            let lo = max(0,Int(floor(l.end.x-half))), hi = min(w-1,Int(ceil(l.end.x+half)))
            let y0 = Int(ceil(l.end.y)), y1 = min(h-1,Int(ceil(l.end.y+H*0.14)))
            guard lo <= hi, y0 <= y1 else { return nil }
            var support:Vec2?
            for y in (y0...y1).reversed() {
                let row = (lo...hi).filter { x in
                    mask[x,y] && (i == 0 ? Double(x) < split : Double(x) >= split)
                }
                if row.count >= 2 {
                    let x = Double(row.reduce(0,+))/Double(row.count) + 0.5
                    support = Vec2(x,Double(y)+1)
                    break
                }
            }
            guard let support, support.y-l.end.y >= 1.3,
                  support.y > silhouette.bounds.maxY-H*0.11 else { return nil }
            soles.append(support)
        }
        var arms = [Limb]()
        for (shoulder,elbow,wrist) in [(leftShoulder,Joint.leftElbow,Joint.leftWrist),(rightShoulder,.rightElbow,.rightWrist)] {
            if let e = point(elbow), let w = point(wrist), w.y < hips.y+H*0.16,
               (H*0.055...H*0.27).contains(shoulder.distance(to:e)), (H*0.045...H*0.25).contains(e.distance(to:w)) {
                if arms.allSatisfy({ $0.hinge.distance(to:e) > H*0.052 && $0.end.distance(to:w) > H*0.062 }) {
                    arms.append(.init(upper:shoulder,hinge:e,end:w))
                }
            }
        }
        return .init(width:w,height:h,facing:facing,hips:hips,neck:neck,nose:nose,legs:legs,soles:soles,arms:arms)
    }

    /// Create editable bones only on the explicit staged bitmap. Root, torso,
    /// head, thighs, knees, ankles and the visible arms retain reference pixels
    /// through the regular native weighted skin rather than flattening poses.
    static func bind(_ plan:Plan,to id:UUID,in project:inout Project) throws {
        guard let i = project.layerIndex(id), project.layers[i].kind == .image,
              project.layers[i].boundBoneIDs.isEmpty, project.layers[i].anim.isEmpty,
              project.layers[i].parentID == nil, project.layers[i].assetID != nil,
              plan.legs.count == 2, plan.soles.count == 2, plan.arms.count <= 2,
              plan.width > 0, plan.height > 0, plan.facing.magnitude == 1,
              project.bones.count < 480 else { throw Failure.invalidRig }
        var p = project
        let original = p.layers[i].bounds
        guard original.width > 0, original.height > 0, original.width <= original.height*1.3 else { throw Failure.invalidRig }
        // The normal bitmap skin grid uses design pixels, not source texels.
        // Give a tiny reference the same useful rig canvas as a large photo,
        // without resampling the original image or changing its aspect ratio.
        let density = max(1,1008/original.height)
        let b = Rect(center:original.center,size:Vec2(original.width,original.height)*density)
        p.layers[i].bounds = b
        func pixel(_ point:Vec2) -> Vec2 {
            Vec2(b.minX+point.x*b.width/Double(plan.width), b.minY+point.y*b.height/Double(plan.height))
        }
        struct Axis {
            let id:UUID, start:Vec2, end:Vec2, angle:Double
        }
        let start = p.bones.count
        let prefix = p.layers[i].name
        var axes = [Axis]()
        func bone(_ key:String,_ name:String,_ point:Vec2,_ end:Vec2, _ parent:Axis? = nil) -> Axis {
            let angle = (end-point).angle
            let location = parent.map { (point-$0.start).rotated(by: -$0.angle) } ?? point
            let value = Bone(name:prefix+" · "+name,parentID:parent?.id,head:location,
                             length:max(1,point.distance(to:end)),
                             restAngle:Angle.normalize(angle-(parent?.angle ?? 0))*Angle.rad2deg,
                             tags:[tag+key])
            let axis = Axis(id:value.id,start:point,end:end,angle:angle)
            axes.append(axis); p.bones.append(value)
            return axis
        }
        let hips = pixel(plan.hips), neck = pixel(plan.neck)
        let mid = hips.lerp(neck,0.52)
        let torso = bone("hips","骨盆",hips,mid)
        let chest = bone("torso","胸",mid,neck,torso)
        _ = bone("head","头",neck,pixel(plan.nose),chest)
        var limbAxes = [[Axis]]()
        var feet = [(sole:Vec2, ankle:Vec2, axis:Axis)]()
        for (j,leg) in plan.legs.enumerated() {
            let suffix = String(j), label = j == 0 ? "一" : "二"
            let hip = pixel(leg.upper), knee = pixel(leg.hinge), ankle = pixel(leg.end), sole = pixel(plan.soles[j])
            let thigh = bone("thigh"+suffix,"大腿"+label,hip,knee,torso)
            let shin = bone("shin"+suffix,"小腿"+label,knee,ankle,thigh)
            let foot = bone("foot"+suffix,"脚"+label,ankle,ankle+Vec2(b.height*0.09*plan.facing,0),shin)
            _ = bone("sole"+suffix,"接地点"+label,sole,sole+Vec2(plan.facing,0),foot)
            limbAxes.append([thigh,shin,foot]); feet.append((sole,ankle,foot))
        }
        for (j,arm) in plan.arms.enumerated() {
            let suffix = String(j), label = j == 0 ? "一" : "二"
            let shoulder = pixel(arm.upper), elbow = pixel(arm.hinge), wrist = pixel(arm.end)
            let upper = bone("arm"+suffix,"上臂"+label,shoulder,elbow,chest)
            let lower = bone("forearm"+suffix,"前臂"+label,elbow,wrist,upper)
            limbAxes.append([upper,lower])
        }
        let ids = p.bones.dropFirst(start).map(\.id)
        p.layers[i].boundBoneIDs = ids
        p.layers[i].bindingMode = .smooth
        p.layers[i].tags.append(plan.facing > 0 ? right : left)
        let spec = p.layers[i].meshSpec()
        let grid = MeshBuilder.grid(bounds:spec.bounds,columns:spec.columns,rows:spec.rows)
        // Opposite legs have separate influences; no global four-bone blend
        // drags the other sole. Preserve the heel/toe patch as a rigid foot.
        let groups = [Array(axes.prefix(3))] + limbAxes
        var paint = [Int:[UUID:Double]]()
        let cell = max(spec.bounds.width/Double(spec.columns),spec.bounds.height/Double(spec.rows))
        for (vertex,point) in grid.positions.enumerated() {
            if let support = feet.min(by:{ abs($0.ankle.x-point.x) < abs($1.ankle.x-point.x) }),
               abs(point.x-support.ankle.x) <= 1.12*cell, point.y >= support.ankle.y-0.55*cell {
                paint[vertex] = [support.axis.id:1]
                continue
            }
            func score(_ a:Axis) -> Double { point.distanceToSegment(a.start,a.end) }
            guard let group = groups.min(by:{ ($0.map(score).min() ?? 0) < ($1.map(score).min() ?? 0) }) else { continue }
            let weights = group.map { ($0.id,1 / pow(score($0)+max(3,cell*0.23),3.0)) }
            let sum = weights.reduce(0) { $0+$1.1 }
            paint[vertex] = Dictionary(uniqueKeysWithValues:weights.map { ($0.0,$0.1/sum) })
        }
        p.layers[i].weightOverrides = paint
        try ProjectFile.validate(p)
        project = p
    }

    enum Failure: Error { case invalidRig }

    struct Motion {
        struct Leg {
            let thigh:Int, shin:Int, foot:Int, sole:Int
            let hip:Vec2, knee:Vec2, ankle:Vec2, contact:Vec2
        }
        let facing:Double
        let legs:[Leg]
        let arms:[(upper:Int,lower:Int)]
        let head:Int?
        let height:Double
        var boneIndices:[Int] { legs.flatMap { [$0.thigh,$0.shin,$0.foot] } + arms.flatMap { [$0.upper,$0.lower] } + (head.map{[$0]} ?? []) }
        var floor:Double { legs.map(\.contact.y).max() ?? 0 }

        init?(_ layer:Layer,in p:Project,pose:Pose) {
            guard layer.kind == .image, layer.tags.contains(right) != layer.tags.contains(left) else { return nil }
            facing = layer.tags.contains(right) ? 1 : -1
            let members = Set(layer.boundBoneIDs)
            func slot(_ name:String) -> Int? {
                let matches = p.bones.indices.filter { members.contains(p.bones[$0].id) && p.bones[$0].tags.contains(tag+name) }
                return matches.count == 1 ? matches.first : nil
            }
            var legs = [Leg]()
            for n in ["0","1"] {
                guard let thigh = slot("thigh"+n), let shin = slot("shin"+n),
                      let foot = slot("foot"+n), let sole = slot("sole"+n),
                      p.bones[shin].parentID == p.bones[thigh].id,
                      p.bones[foot].parentID == p.bones[shin].id,
                      p.bones[sole].parentID == p.bones[foot].id else { return nil }
                let hip = pose.restHead(p.bones[thigh]), knee = pose.restHead(p.bones[shin])
                let ankle = pose.restHead(p.bones[foot]), contact = pose.restHead(p.bones[sole])
                legs.append(.init(thigh:thigh,shin:shin,foot:foot,sole:sole,hip:hip,knee:knee,ankle:ankle,contact:contact))
            }
            self.legs = legs
            self.arms = ["0","1"].compactMap { n in
                guard let a = slot("arm"+n), let b = slot("forearm"+n), p.bones[b].parentID == p.bones[a].id else { return nil }
                return (a,b)
            }
            head = slot("head")
            height = layer.bounds.height
        }

        /// Admit only the neutral, single-layer profile skin created from
        /// the measured cutout contract. Existing animation, additional
        /// controls, handmade constraints or a multi-piece rig stay untouched.
        func continuousLayer(group:Layer,in p:Project) -> Layer? {
            guard group.childIDs.count == 1, let image = p.layer(group.childIDs[0]),
                  image.kind == .image, image.parentID == group.id, image.anim.isEmpty,
                  !image.tags.contains(FilmReferenceRig.flat), !image.hasVisualEffects,
                  image.maskStencils.isEmpty, image.timelineBlock == nil,
                  image.bindingMode == .smooth, image.assetID != nil,
                  image.warpCage == nil, image.pathFollow == nil, image.smartChannels == nil, !image.hasCurvers,
                  image.weightOverrides?.count ?? 0 > 45, let head,
                  (48...8192).contains(height), image.boundBoneIDs.count == 11+arms.count*2 else { return nil }
            let members = Set(image.boundBoneIDs)
            let bones = p.bones.filter { members.contains($0.id) }
            let ids = Set(bones.map(\.id))
            guard ids.count == members.count, bones.allSatisfy({ bone in
                bone.anim.isEmpty && bone.ikTargetID == nil && bone.ikChain == nil && !bone.isIKTarget &&
                bone.constraints == nil && bone.dynamics == nil && bone.fkFollow == nil &&
                bone.smartChannels == nil && bone.squashStretch == nil && bone.parentCuts == nil &&
                (bone.parentID.map(ids.contains) ?? true)
            }), p.actionList.isEmpty, p.actionInstanceList.isEmpty, p.smartBoneList.isEmpty, p.rigSets?.isEmpty != false else { return nil }
            let rest = Pose(project:p,time:0)
            let headBone = p.bones[head]
            let neck = rest.restHead(headBone)
            let headDirection = (rest.boneTail(headBone).x-neck.x)*facing
            guard headDirection > height*0.035, legs[0].contact.x < legs[1].contact.x-height*0.05,
                  abs(legs[1].contact.y-legs[0].contact.y) < height*0.10,
                  legs.allSatisfy({ leg in
                    let reach = leg.hip.distance(to:leg.knee)+leg.knee.distance(to:leg.ankle)
                    return (0.23...0.66).contains(reach/height) && leg.contact.y > leg.ankle.y
                  }) else { return nil }
            return image
        }

        /// Read the actual triangle mesh at each measured *texture* point.
        /// A sole-labeled bone alone is not proof that its pixels are pinned.
        func textureContacts(skin:Layer,pose:Pose) throws -> [Vec2] {
            let mesh = try CurverImageGrid(layer:skin,pose:pose)
            return try legs.map { leg in
                guard mesh.bounds.contains(leg.contact) else { throw Failure.invalidRig }
                let u = (leg.contact.x-mesh.bounds.minX)/mesh.bounds.width*Double(mesh.columns)
                let v = (leg.contact.y-mesh.bounds.minY)/mesh.bounds.height*Double(mesh.rows)
                let x = min(mesh.columns-1,max(0,Int(u))), y = min(mesh.rows-1,max(0,Int(v)))
                let a = u-Double(x), b = v-Double(y), row = mesh.columns+1, i = y*row+x
                let p = mesh.vertices
                if a+b <= 1 { return p[i]*(1-a-b)+p[i+1]*a+p[i+row]*b }
                return p[i+1]*(1-b)+p[i+row]*(1-a)+p[i+row+1]*(a+b-1)
            }
        }

        /// Solve the complete passage on one distance clock. The planted sole
        /// cancels *all* root travel on that interval, including at hard cuts.
        /// A stance can be a double-support touchdown, not a speed reset.
        func continuousPose(progress:Double,time:Double,travel:Double,scale:Double,in p:inout Project) throws -> Double {
            let distance = abs(travel)/scale
            let lengths = legs.map { ($0.hip.distance(to:$0.knee),$0.knee.distance(to:$0.ankle)) }
            guard distance.isFinite, (1...12_000).contains(distance),
                  let shortest = lengths.map({ $0.0+$0.1 }).min(), shortest > 0 else { throw Failure.invalidRig }
            let steps = max(2,Int(ceil(distance/(shortest*0.40))))
            guard steps <= 48 else { throw Failure.invalidRig }
            let phase = min(1,max(0,progress))*Double(steps)
            let stance = min(steps-1,Int(phase)), u = phase-Double(stance)
            let advance = progress*distance
            let ease = u*u*(3-2*u), bounce = pow(sin(.pi*u),2)
            func anchor(_ i:Int) -> Double {
                if i <= 0 { return 0 }
                if i >= steps-1 { return distance }
                return (Double(i)+0.5)*distance/Double(steps)
            }
            let targets = legs.enumerated().map { i,leg -> Vec2 in
                let footDown = i == stance%2
                let base = footDown ? anchor(stance) : anchor(stance-1)+(anchor(stance+1)-anchor(stance-1))*ease
                let lift = footDown ? 0 : bounce*min(height*0.049,0.42*distance/Double(steps))
                return Vec2(leg.ankle.x+facing*(base-advance),floor-(leg.contact.y-leg.ankle.y)-lift)
            }
            var dip = height*0.016*bounce
            for i in legs.indices {
                let radius = (lengths[i].0+lengths[i].1)*0.992, dx = targets[i].x-legs[i].hip.x
                guard abs(dx) < radius else { throw Failure.invalidRig }
                dip = max(dip,targets[i].y-legs[i].hip.y-sqrt(radius*radius-dx*dx))
            }
            guard dip <= height*0.14 else { throw Failure.invalidRig }
            func set(_ bone:Int,_ degrees:Double) {
                p.bones[bone].anim.rotation.setKey(time:time,value:degrees,easing:.linear)
            }
            for i in legs.indices {
                let leg = legs[i], (l1,l2) = lengths[i]
                let target = targets[i]-Vec2(0,dip)
                let length = target.distance(to:leg.hip)
                guard length > abs(l1-l2)+1e-4, length < l1+l2-1e-4 else { throw Failure.invalidRig }
                let a = (leg.knee-leg.hip).angle, b = (leg.ankle-leg.knee).angle
                let bend = Angle.normalize(a-(leg.ankle-leg.hip).angle)
                let angles = IK.solve(root:leg.hip,l1:l1,l2:l2,target:target,bend:abs(bend) > 0.08 ? bend : -facing)
                let upper = Angle.normalize(angles.a-a)*Angle.rad2deg
                let lower = Angle.normalize(angles.b-b)*Angle.rad2deg
                set(leg.thigh,upper); set(leg.shin,lower-upper); set(leg.foot,-lower)
            }
            let swing = sin(phase * .pi)
            for (i,arm) in arms.enumerated() {
                let side = i == 0 ? 1.0 : -1.0
                set(arm.upper,-side*facing*13*swing)
                set(arm.lower,side*facing*5*swing)
            }
            if let head { set(head,facing*2*swing) }
            return dip
        }

        /// Write ordinary FK keys using the native analytic IK solver.
        /// During the middle of each gait, stance targets cancel actual eased
        /// travel, not just a timer. Plant each measured sole at stage height.
        /// Return the necessary pelvis drop in unscaled source coordinates.
        func pose(u:Double,time:Double,travel:Double,scale:Double,walking:Bool,lookBack:Bool,wave:Double = 0,in p:inout Project) -> Double {
            let distance = walking ? abs(travel)/scale : 0
            let strideLimit = max(8,(legs.map { $0.hip.distance(to:$0.knee)+$0.knee.distance(to:$0.ankle) }.min() ?? height)*0.65)
            let loops = max(1,Int(ceil(distance/strideLimit)))
            let stride = distance/Double(loops)
            let eased = u*u*(3-2*u)
            let env = min(1,9*u,9*(1-u))
            let cycle = eased*Double(loops)
            let targets:[Vec2] = legs.enumerated().map { i, leg in
                let phase = (cycle+Double(i)*0.5).truncatingRemainder(dividingBy:1)
                let swing = max(0,2*phase-1)
                let a = swing*swing*(3-2*swing)
                let shift = phase < 0.5 ? (0.25-phase)*stride : (a-0.5)*stride*0.5
                let lift = sin(.pi*swing)*min(height*0.085,stride*0.32)
                return Vec2(leg.ankle.x+facing*shift*env,
                            floor-(leg.contact.y-leg.ankle.y)-lift*env)
            }
            var dip = walking ? height*0.027*env : 0
            for (leg,target) in zip(legs,targets) {
                let reach = (leg.hip.distance(to:leg.knee)+leg.knee.distance(to:leg.ankle))*0.992
                let maxY = leg.hip.y + sqrt(max(0,reach*reach-pow(target.x-leg.hip.x,2)))
                dip = max(dip,target.y-maxY)
            }
            func set(_ bone:Int,_ degrees:Double) {
                p.bones[bone].anim.rotation.setKey(time:time,value:degrees,easing:.linear)
            }
            for (leg,target) in zip(legs,targets) {
                let a = (leg.knee-leg.hip).angle, b = (leg.ankle-leg.knee).angle
                let bend = Angle.normalize(a-(leg.ankle-leg.hip).angle)
                let angles = IK.solve(root:leg.hip,l1:leg.hip.distance(to:leg.knee),l2:leg.knee.distance(to:leg.ankle),
                                      target:target-Vec2(0,dip),bend:abs(bend) > 0.08 ? bend : -facing)
                let upper = Angle.normalize(angles.a-a)*Angle.rad2deg
                let lower = Angle.normalize(angles.b-b)*Angle.rad2deg
                set(leg.thigh,upper); set(leg.shin,lower-upper)
                set(leg.foot,-lower)
            }
            let arc = distance > 1 ? sin(cycle*2 * .pi)*env : 0
            for (i,arm) in arms.enumerated() {
                let side = i == 0 ? 1.0 : -1.0
                if i == 0 && wave > 0 {
                    set(arm.upper,-facing*wave)
                    set(arm.lower,-facing*min(35,wave*0.3))
                } else {
                    set(arm.upper,-side*facing*15*arc)
                    set(arm.lower,side*facing*(5*arc+3*abs(arc)))
                }
            }
            if let head { set(head,facing*(lookBack ? -8*sin(.pi*u) : 2*arc)) }
            return dip
        }
    }
}
