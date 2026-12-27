import Foundation

public struct CameraState: Hashable {
    public var zoom: Double
    public var center: Vec2
    public init(zoom: Double = 1, center: Vec2 = .zero) { self.zoom = zoom; self.center = center }
}

public struct ParticleInstance: Hashable {
    public var transform: AffineTransform
    public var opacity: Double
}

/// xorshift64* – deterministic randomness so particles look the same on every render / export frame.
public struct SeededRandom {
    public var state: UInt64
    public init(seed: Int) { state = (UInt64(truncatingIfNeeded: seed) &* 0x9E3779B97F4A7C15) | 1 }
    public mutating func next() -> Double {
        state ^= state >> 12; state ^= state << 25; state ^= state >> 27
        // Parentheses matter: `>>` binds tighter than `&*`, so without them the value is hashed by a shifted constant.
        return Double((state &* 0x2545F4914F6CDD1D) >> 11) / Double(1 << 53)
    }
    public mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
}

/// Fully evaluated scene at one instant: bone matrices, layer transforms, visibility, particles.
public struct Pose {
    public let project: Project
    public let time: Double
    public private(set) var boneRest: [UUID: AffineTransform] = [:]
    public private(set) var boneWorld: [UUID: AffineTransform] = [:]
    private var segmentLength:[UUID:Double] = [:]
    public private(set) var layerTransform: [UUID: AffineTransform] = [:]
    /// Source alpha is keyed before display visibility. Hiding a matte never erases its coverage.
    private(set) var stencilOpacity: [UUID: Double] = [:]
    public private(set) var layerOpacity: [UUID: Double] = [:]
    public private(set) var activeChild: [UUID: UUID] = [:]
    private(set) var switchDrawings: [UUID: VectorArt] = [:]
    // Exact local rotations exposed to the offline FK baker. Factoring
    // rotations back out of a sheared or mirrored world matrix is ambiguous.
    private(set) var chainRotations: [UUID: Double] = [:]
    /// Exact signed local deltas after FK, constraints and live IK. Reversing a
    /// world matrix would give false answers for mirrors and scaled parents.
    private(set) var dialRotations: [UUID: Double] = [:]
    // Opt-in numeric witnesses for the curve editor. Ordinary rendering
    // neither requests nor allocates entries for these dictionaries.
    private(set) var curveBoneValues: [UUID:[BoneProperty:Double]] = [:]
    private(set) var curveLayerValues: [UUID:[LayerProperty:Double]] = [:]
    public private(set) var inactiveBoneIDs = Set<UUID>()
    public private(set) var inactiveRigLayers = Set<UUID>()
    public private(set) var particleTransforms: [UUID: [ParticleInstance]] = [:]
    /// Layer id → index in `project.layers`, so parent lookups stay O(1) on big stages.
    private var layerIndex: [UUID: Int] = [:]
    public var camera: CameraState
    public private(set) var depthPlanes: DepthPlanes?
    private(set) var pathSamples = [UUID: PathSample]()
    private(set) var pathBends = [UUID: PathBend]()

    /// Same evaluated effect values for Metal, standalone SVG and HTML.
    /// The timeline's base effect keys remain editable, as do the dial stops.
    func evaluatedEffects(_ layer:Layer) -> LayerEffects {
        let source = layerAt(layer.id) ?? layer
        let base = source.effectSettings.reservingSmartEffects(source.smartChannels).sampled(at:time)
        guard source.hasSmartEffects else { return base }
        return base.applyingSmartEffects(SmartChannelTrack.sample(source.smartChannels,rotations:dialRotations))
    }

    public init(project source:Project,time t:Double) {
        self.init(project:source,time:t,applySubjectCamera:true)
    }

    /// Re-evaluate only the optical transforms for a render-only pupil ray.
    /// Undo the parallel projection already applied by Pose, never apply it
    /// twice. Pinholes still project the original layer geometry at draw time.
    static func projectedPupil(project:Project,time:Double,tap:Vec2) throws -> Pose {
        var pose = Pose(project:project,time:time)
        guard let old = pose.depthPlanes else { throw ProjectedPupil.Problem.ray }
        let ray = try old.pupil(tap,time:time,canvasWidth:project.canvasWidth,zoom:pose.camera.zoom,
                                center:pose.camera.center) {
            var origins = [UUID:Vec2]()
            origins.reserveCapacity(project.layers.count)
            for layer in project.layers {
                // The stored Pose already contains ordinary parallel
                // projection. Undo it before measuring physical X/Y.
                let before = old[layer.id]?.projection.inverted ?? .identity
                let placement = pose.layerTransform[layer.id] ?? .identity
                origins[layer.id] = (before*placement).apply(layer.pivot)
            }
            return origins
        }
        pose.depthPlanes = ray
        for l in project.layers {
            guard let before = old[l.id]?.projection, let after = ray[l.id]?.projection,
                  after != before else { continue }
            pose.layerTransform[l.id] = after * before.inverted * (pose.layerTransform[l.id] ?? .identity)
        }
        return pose
    }

    /// Editor/Agent measurement of actual stage geometry, before subject
    /// camera and depth-plane projection. Keep constraints and action mixing.
    static func unprojected(project:Project,time:Double) -> Pose {
        Pose(project:project,time:time,applySubjectCamera:false)
    }

    private static func trackCamera(_ project:Project,at t:Double) -> CameraState {
        let cam = project.camera
        let zoom = cam.zoom.value(at: t)
        if (cam.useTrackCenter || !cam.x.isEmpty || !cam.y.isEmpty) && !(cam.x.isEmpty && cam.y.isEmpty) {
            return CameraState(zoom: zoom, center: Vec2(
                cam.x.isMuted ? project.canvasWidth / 2 : cam.x.value(at: t),
                cam.y.isMuted ? project.canvasHeight / 2 : cam.y.value(at: t)))
        } else {
            return CameraState(zoom: zoom, center: Vec2(project.canvasWidth / 2, project.canvasHeight / 2))
        }
    }

    /// The exact native camera is independent of the skeleton and paint
    /// for an ordinary flat cut. A clip, linked action, dial, subject
    /// constraint or depth rig still requires the complete pose.
    static func independentCamera(_ project:Project,at time:Double) -> CameraState? {
        let lens=project.camera
        guard time.isFinite,lens.multiplane==nil,lens.subjectCues==nil,lens.smartChannels==nil,
              project.actionInstanceList.isEmpty,
              !project.linkedSceneList.contains(where:{ $0.actionPlayback != nil }) else { return nil }
        return trackCamera(project,at:time)
    }

    static func curveEvaluation(project:Project,time:Double,bones:Set<UUID>,layers:Set<UUID>) -> Pose {
        Pose(project:project,time:time,applySubjectCamera:true,curveBones:bones,curveLayers:layers)
    }

    private init(project source:Project,time t:Double,applySubjectCamera:Bool,
                 curveBones:Set<UUID> = [],curveLayers:Set<UUID> = []) {
        // Keep the authored project available to editors. Only this evaluation gets
        // the mixed tracks, before Smart Bones, live IK, parenting and camera projection.
        self.project = source
        var project = source.evaluatingActions(at: t)
        self.time = t
        self.camera = CameraState()
        let rigs = RigActivation(project, at: t)
        inactiveBoneIDs = rigs.inactive

        for (i, l) in project.layers.enumerated() where layerIndex[l.id] == nil { layerIndex[l.id] = i }
        let restOrder = project.orderedBones
        for bone in restOrder {
            let local = AffineTransform.translation(bone.head)
                * AffineTransform.rotation(radians: bone.restAngle * Angle.deg2rad)
            let parent = bone.parentID.flatMap { boneRest[$0] } ?? .identity
            boneRest[bone.id] = parent * local
        }
        // Only the animation graph is time-varying. Bind matrices above
        // always use the original rest hierarchy, including for skin weights.
        let hasCuts = project.bones.contains { $0.parentCuts != nil }
        if hasCuts { project = project.parented(at: t) }
        var evaluationOrder = hasCuts ? project.orderedBones : restOrder
        // Smart bones: the source bone's keyed rotation drives other properties (Moho "Smart Bones").
        var smartBoneRotation: [UUID: Double] = [:]
        var smartLayerX: [UUID: Double] = [:], smartLayerY: [UUID: Double] = [:]
        var smartLayerScale: [UUID: Double] = [:], smartLayerOpacity: [UUID: Double] = [:]
        var smartSwitch: [UUID: Double] = [:]
        for sb in project.smartBoneList where sb.enabled && !rigs.inactive.contains(sb.boneID) {
            guard let src = project.bone(sb.boneID) else { continue }
            let u = sb.output(at: src.anim.rotation.value(at: t))
            for target in sb.targets {
                switch target.kind {
                case .layerSwitch:
                    // Dead zone near inputMin; the rest pose (u ≈ 0.5) rounds to the `from` child, keyed switches keep working.
                    let v = u <= 0.2 ? target.from : target.from + (target.to - target.from) * ((u - 0.2) / 0.8)
                    if Int(v.rounded()) != Int(target.from.rounded()) { smartSwitch[target.targetID] = v }
                default:
                    // Continuous outputs: neutral (= from) at rest, towards `to` past 50 % of the range.
                    let w = max(0, min(1, (u - 0.5) * 2))
                    let v = target.from + (target.to - target.from) * w
                    if abs(v - target.from) > 1e-9 {
                        switch target.kind {
                        case .boneRotation: smartBoneRotation[target.targetID] = v
                        case .layerX: smartLayerX[target.targetID] = v
                        case .layerY: smartLayerY[target.targetID] = v
                        case .layerScale: smartLayerScale[target.targetID] = v
                        case .layerOpacity: smartLayerOpacity[target.targetID] = v
                        case .layerSwitch: break
                        }
                    }
                }
            }
        }
        // Signed rotation drivers cascade through an acyclic dependency
        // graph. Authored tracks stay intact; only this pose's copy changes.
        // Legacy feedback branches use the old snapshot, not iteration.
        if project.bones.contains(where: { $0.smartChannels != nil }) {
            var raw: [UUID: Double] = [:], snapshot: [UUID: Double] = [:]
            for b in project.bones where !rigs.inactive.contains(b.id) {
                let value = b.anim.rotation.isEmpty ? (smartBoneRotation[b.id] ?? 0) : b.anim.rotation.value(at: t)
                raw[b.id] = value
                snapshot[b.id] = b.constraints?.clamp(value) ?? value
            }
            let resolved = SmartChannelTrack.rotationInputs(project.bones,raw:raw)
            for i in project.bones.indices where project.bones[i].smartChannels != nil {
                let b = project.bones[i]
                guard raw[b.id] != nil else { continue }
                let inputs = resolved.unresolved.contains(b.id) ? snapshot : resolved.angles
                var changes = SmartChannelTrack.sample(b.smartChannels, rotations: inputs)
                // The rotational contribution was sampled before this
                // target's angle was changed, including for legacy cycles.
                changes[.boneRotation] = resolved.deltas[b.id] ?? 0
                guard changes.values.contains(where:{ $0 != 0 }) else { continue }
                var a = b.anim
                func add(_ key: SmartProperty, _ track: inout Track) {
                    guard let delta = changes[key], delta != 0 else { return }
                    let value = key == .boneRotation && track.isEmpty ? (smartBoneRotation[b.id] ?? 0) : track.value(at: t)
                    var result = value + delta
                    if key == .boneScaleX || key == .boneScaleY { result = SmartChannelTrack.scale(value, delta) }
                    track = Track(defaultValue: result, keys: [Keyframe(id: b.id, time: t, value: result, easing: .linear)])
                }
                add(.boneX, &a.x); add(.boneY, &a.y); add(.boneRotation, &a.rotation)
                add(.boneScaleX, &a.scaleX); add(.boneScaleY, &a.scaleY)
                project.bones[i].anim = a
            }
            evaluationOrder = project.orderedBones
        }
        // FK and the descendants rebuilt after live IK use identical rotation priorities.
        // A solved joint still overrides this value, but a driven finger must keep its pose.
        let hasFKFollow = source.bones.contains { $0.fkFollow != nil }
        var directBones = [UUID:Bone]()
        if hasFKFollow {
            for b in source.bones where directBones[b.id] == nil { directBones[b.id] = b }
        }
        // Read authored FK tracks at each delayed sample time. Following a
        // world matrix (or constructing a Pose recursively) would import parent
        // motion twice and make an otherwise bounded graph exponential.
        func atOffset(_ t:Double, _ frames:Int) -> Double {
            let clock=source.frameClock
            let frame=t*clock.rate
            // Shift integral samples on the frame grid, not just in Double
            // seconds. A one-ulp negative error would miss a held key.
            if abs(frame-frame.rounded()) < 1e-9, let n=Int(exactly:frame.rounded()-Double(frames)) {
                return max(0,min(source.duration,clock.seconds(n)))
            }
            return max(0,min(source.duration,t-clock.seconds(frames)))
        }
        func shifted(_ b:Bone, _ axis:FKFollowSpec.Axis, _ tt:Double, _ depth:Int, _ visited:Set<UUID>) -> Vec2? {
            guard depth <= 16, !visited.contains(b.id), !rigs.inactive.contains(b.id) else { return nil }
            var value:Vec2
            switch axis {
            case .position:value = Vec2(b.anim.x.value(at:tt),b.anim.y.value(at:tt))
            case .rotation:value = Vec2(b.anim.rotation.value(at:tt),0)
            case .scale:value = Vec2(b.anim.scaleX.value(at:tt),b.anim.scaleY.value(at:tt))
            }
            if let f=b.fkFollow?[axis], f.isValid, let driver=directBones[f.source],
               let lag=shifted(driver,axis,atOffset(tt,f.frames),depth+1,visited.union([b.id])) {
                value = value.lerp(lag,f.mix)
            }
            if axis == .rotation { value.x = b.constraints?.clamp(value.x) ?? value.x }
            return value.x.isFinite && value.y.isFinite ? value : nil
        }
        func follow(_ b:Bone, _ axis:FKFollowSpec.Axis, _ own:Vec2) -> Vec2 {
            guard let f=b.fkFollow?[axis], f.isValid, let driver=directBones[f.source],
                  let lag=shifted(driver,axis,atOffset(t,f.frames),1,[b.id]) else { return own }
            let mixed = own.lerp(lag,f.mix)
            return mixed.x.isFinite && mixed.y.isFinite ? mixed : own
        }
        // Only touch the evaluation copy. The editable project, original
        // manual curves and delayed source inputs must stay intact. Descendants
        // rebuilt after a solve must see the same offsets as ordinary FK.
        if hasFKFollow {
            var updated=false
            for i in project.bones.indices where project.bones[i].fkFollow != nil {
                let b=project.bones[i]
                if b.fkFollow?.position != nil {
                    let xy=follow(b,.position,Vec2(b.anim.x.value(at:t),b.anim.y.value(at:t)))
                    project.bones[i].anim.x=Track(defaultValue:xy.x)
                    project.bones[i].anim.y=Track(defaultValue:xy.y)
                    updated=true
                }
                if b.fkFollow?.scale != nil {
                    let size=follow(b,.scale,Vec2(b.anim.scaleX.value(at:t),b.anim.scaleY.value(at:t)))
                    project.bones[i].anim.scaleX=Track(defaultValue:size.x)
                    project.bones[i].anim.scaleY=Track(defaultValue:size.y)
                    updated=true
                }
            }
            if updated { evaluationOrder=project.orderedBones }
        }
        func rotationDelta(_ bone: Bone) -> Double {
            let track = bone.anim.rotation
            let angle = track.isEmpty ? (smartBoneRotation[bone.id] ?? 0) : track.value(at: t)
            let value = follow(bone,.rotation,Vec2(angle,0)).x
            return bone.constraints?.clamp(value) ?? value
        }
        func place(_ bone:Bone, rotation rotDelta:Double) {
            let a = bone.anim
            let scale = bone.sampledScale(at:t)
            if bone.independentLength==true,scale.x.isFinite,scale.x>1e-6 {
                segmentLength[bone.id]=scale.x
            }
            // Translation is a world-aligned offset layered on top of the parent chain.
            dialRotations[bone.id] = rotDelta
            if curveBones.contains(bone.id) {
                curveBoneValues[bone.id] = [.rotation:rotDelta,.x:a.x.value(at:t),.y:a.y.value(at:t),
                                            .scaleX:scale.x,.scaleY:scale.y]
            }
            let local = AffineTransform.translation(bone.head)
                * AffineTransform.rotation(radians: (bone.restAngle + rotDelta) * Angle.deg2rad)
                * AffineTransform.scale(scale.x,scale.y)
            let parent = parentBasis(of: bone)
            boneWorld[bone.id] = AffineTransform.translation(Vec2(a.x.value(at: t), a.y.value(at: t))) * (parent * local)
        }
        for bone in evaluationOrder where !rigs.inactive.contains(bone.id) { place(bone,rotation:rotationDelta(bone)) }
        // Live IK: bones with an IK target re-aim their two-bone chain every frame (no bake needed).
        var ikBones = evaluationOrder.filter { $0.ikTargetID != nil && !rigs.inactive.contains($0.id) }
        if !ikBones.isEmpty {
            var children = [UUID: [Bone]]()
            for bone in evaluationOrder {
                if let id = bone.parentID { children[id, default: []].append(bone) }
            }
            if hasCuts && ikBones.count > 1 {
                // Sorting by tip fails when a short chain is handed to a
                // proximal joint of a longer one. Its pivot must solve last.
                var order = [UUID: Int](), rootOrder = [UUID: Int]()
                for (i, b) in evaluationOrder.enumerated() { order[b.id] = i }
                for tip in ikBones {
                    let root = project.ikJoints(for: tip, length: tip.ikChain?.count ?? 2).last
                    rootOrder[tip.id] = order[root?.id ?? tip.id]
                }
                ikBones.sort { (rootOrder[$0.id] ?? 0) < (rootOrder[$1.id] ?? 0) }
            }
            func rebuild(_ bone: Bone) {
                place(bone,rotation:forcedRotation[bone.id] ?? rotationDelta(bone))
            }
            func rebuildSubtree(_ id: UUID) {
                var frontier = children[id] ?? []
                var visited: Set<UUID> = [id]
                while let b = frontier.popLast() {
                    guard visited.insert(b.id).inserted, !rigs.inactive.contains(b.id) else { continue }
                    rebuild(b)
                    frontier.append(contentsOf: children[b.id] ?? [])
                }
            }
            var forcedRotation: [UUID: Double] = [:]
            for bone in ikBones {
                // Independent editable chains opt in. A broken controller
                // falls back to FK, never to a different two-joint topology.
                if let chain = bone.ikChain {
                    let w = chain.influence.value(at: t)
                    guard let goal = bone.ikGoal(at:t,resolve:{ id in
                        rigs.inactive.contains(id) ? nil : boneWorld[id]?.apply(.zero)
                    }) else { continue }
                    let joints = Array(project.ikJoints(for: bone, length: chain.count).reversed())
                    guard let first = joints.first, joints.count == chain.count,
                          joints.allSatisfy({ boneWorld[$0.id] != nil }) else { continue }
                    if w == 0 {
                        for joint in joints { chainRotations[joint.id] = rotationDelta(joint) }
                        continue
                    }
                    let parentMatrix = parentBasis(of: first)
                    guard let solution = IK.solveChain(joints, time: t, parent: parentMatrix,
                                                       target: goal, fk: joints.map(rotationDelta), blend: w)
                    else { continue }
                    for (joint, value) in zip(joints, solution) {
                        forcedRotation[joint.id] = value
                        chainRotations[joint.id] = value
                    }
                    rebuild(first)
                    rebuildSubtree(first.id)
                    continue
                }
                // A deleted or unresolved handle leaves the existing pose intact.
                guard let tid = bone.ikTargetID, let targetWorld = boneWorld[tid],
                      let parent = bone.parentID.flatMap({ project.bone($0) }) else { continue }
                let target = targetWorld.apply(.zero)
                if parent.ikLocked == true || bone.ikLocked == true || parent.parentCut(at: t) != nil ||
                    parent.squashStretch != nil || bone.squashStretch != nil {
                    // Legacy analytic IK has no local angle lock or affine
                    // parent-space input. Use the constrained path only when
                    // opted in, leaving existing documents unchanged.
                    let pair = [parent, bone]
                    guard let solution = IK.solveChain(pair, time: t, parent: parentBasis(of: parent),
                                                       target: target, fk: pair.map(rotationDelta), blend: 1) else { continue }
                    for (joint, value) in zip(pair, solution) { forcedRotation[joint.id] = value }
                    rebuild(parent)
                    rebuildSubtree(parent.id)
                    continue
                }
                let root = (boneWorld[parent.id] ?? .identity).apply(.zero)
                var sol = IK.solve(root: root, l1: parent.length, l2: bone.length, target: target, bend: bone.bendSign)
                let grandWorldAngle = parent.parentID.flatMap { boneWorld[$0]?.rotation } ?? 0
                let parentRestWorld = grandWorldAngle + parent.restAngle * Angle.deg2rad
                var dA = Angle.difference(sol.a, parentRestWorld) * Angle.rad2deg
                if let c = parent.constraints { dA = c.clamp(dA) }
                let aA = parentRestWorld + dA * Angle.deg2rad
                let elbow = root + Vec2(cos(aA), sin(aA)) * parent.length
                var dB = Angle.normalize(atan2(target.y - elbow.y, target.x - elbow.x) - aA - bone.restAngle * Angle.deg2rad) * Angle.rad2deg
                if let c = bone.constraints { dB = c.clamp(dB) }
                _ = sol
                forcedRotation[parent.id] = dA
                forcedRotation[bone.id] = dB
                sol = (a: aA, b: aA + (bone.restAngle + dB) * Angle.deg2rad)
                rebuild(parent)
                rebuild(bone)
                rebuildSubtree(parent.id)
            }
        }
        // A protected layer evaluates its authored local animation and mixed
        // action at the output frame. Camera, skeleton and each parent still
        // evaluate independently at the actual sub-frame, preserving occlusion.
        let rayTime = t
        let frameTime = source.camera.exposureFrameTime
        let held = frameTime.map { source.evaluatingActions(at: $0) }
        var switchPairs = [VectorSwitchInterpolation.Pair]()
        var sampledCurveGuides = [CurveRailFrame:GuidePath?]()
        // Only a scoped finite-pupil alpha plate interprets an unkeyed -1
        // as registration. Keep the legacy empty-track scale precedence for
        // every ordinary image, vector, rig, and disabled optical path.
        let optics = source.camera.multiplane
        let mayReflectPlate = optics?.enabled == true && optics?.photoDefocus?.iris != nil &&
            source.layers.contains {
                !$0.visible && $0.kind == .image &&
                    ($0.anim.scaleX.defaultValue == -1 || $0.anim.scaleY.defaultValue == -1)
            }
        let reflectedPlateCandidates = mayReflectPlate ? CompositeMaskGraph.pupilAlphaPlateIDs(in:source) : []
        for (index, layer) in project.layers.enumerated() {
            let pin = layer.holdLocalShutter == true && held != nil
            let t = pin ? (frameTime ?? rayTime) : rayTime
            let a = pin ? (held?.layers[index].anim ?? layer.anim) : layer.anim
            let pivot = layer.pivot
            let d = SmartChannelTrack.sample(layer.smartChannels, rotations: dialRotations)
            let dx = (a.x.isEmpty ? (smartLayerX[layer.id] ?? 0) : a.x.value(at: t)) + (d[.layerX] ?? 0)
            let dy = (a.y.isEmpty ? (smartLayerY[layer.id] ?? 0) : a.y.value(at: t)) + (d[.layerY] ?? 0)
            let sc = smartLayerScale[layer.id]
            let plate = reflectedPlateCandidates.contains(layer.id) && !layer.visible
                ? MaskStackEdit.PupilPlateRegistration(layer:layer) : nil
            let sx = SmartChannelTrack.scale(a.scaleX.isEmpty ? (sc ?? (plate?.mirrored == true ? -1 : 1)) : a.scaleX.value(at: t),
                                             d[.layerScaleX] ?? 0)
            let sy = SmartChannelTrack.scale(a.scaleY.isEmpty ? (sc ?? (plate?.mirroredY == true ? -1 : 1)) : a.scaleY.value(at: t),
                                             d[.layerScaleY] ?? 0)
            let rotation = a.rotation.value(at: t) + (d[.layerRotation] ?? 0)
            let m = AffineTransform.translation(pivot + Vec2(dx, dy))
                * AffineTransform.rotation(radians: rotation * Angle.deg2rad)
                * AffineTransform.scale(sx, sy)
                * AffineTransform.translation(-pivot)
            layerTransform[layer.id] = m
            let opacityTime = layer.holdOpacityShutter == true ? (frameTime ?? t) : t
            let opacity = layer.holdOpacityShutter == true ? (held?.layers[index].anim.opacity ?? a.opacity) : a.opacity
            var op = opacity.isEmpty ? (smartLayerOpacity[layer.id] ?? 1) : opacity.value(at:opacityTime)
            if let change = d[.layerOpacity] { op = min(1, max(0, op + change)) }
            if curveLayers.contains(layer.id) {
                // These are the exact local inputs used above, before
                // binding, parent matrices, path-follow and display gates.
                curveLayerValues[layer.id] = [.x:dx,.y:dy,.rotation:rotation,
                                               .scaleX:sx,.scaleY:sy,.opacity:op]
            }
            if op != 1 { stencilOpacity[layer.id] = max(0, min(1, op)) }
            let inactive = rigs.hides(layer)
            if inactive { inactiveRigLayers.insert(layer.id) }
            let onStage = (layer.stageLane?.span?.contains(t) ?? true) && layer.timelineBlock?.shown(at:t) != false
            // A dial can suppress display, never override an eye, an inactive
            // rig, a cut or an ancestor. Keep the direct matte's authored
            // stencil alpha intact, just like an ordinary hidden source.
            let gateOpen = (d[.layerVisibility] ?? 1) == 1
            layerOpacity[layer.id] = layer.visible && !inactive && onStage && gateOpen ? op : 0
            if layer.kind == .switchLayer, !layer.childIDs.isEmpty {
                // The source clock affects only the picture selector. Placement,
                // masks, rigging, and camera tracks remain in project time.
                // A muted destination holds its setup child. Source-track
                // mute, in contrast, only removes that action's contribution.
                let raw = a.switchIndex.isMuted ? a.switchIndex.defaultValue :
                    (smartSwitch[layer.id] ?? a.switchIndex.value(at: layer.stageSwitchTime(at: t))) + (d[.layerSwitch] ?? 0)
                let i = Int(max(0, min(Double(layer.childIDs.count - 1), raw.rounded())))
                let chosen = layer.childIDs[i]
                activeChild[layer.id] = chosen
                // An action- or smart-bone-owned selector stays discrete.
                // Interpolating its temporary sampled index would invent keys.
                if layer.switchChildInterpolation == true, smartSwitch[layer.id] == nil,
                   d[.layerSwitch] == nil, source.layers.indices.contains(index),
                   source.layers[index].id == layer.id, source.layers[index].anim.switchIndex == a.switchIndex,
                   let pair = VectorSwitchInterpolation.pair(layer, track:a.switchIndex, time:t, chosen:chosen) {
                    switchPairs.append(pair)
                }
            }
            if layer.kind == .particle, let ps = layer.particle {
                if let curve = ps.curve {
                    // Child channels are the per-slot performance, not a second
                    // bank transform. Group animation is composed below once.
                    layerTransform[layer.id] = .identity
                    layerOpacity[layer.id] = layer.visible && !inactive && onStage ? 1 : 0
                    stencilOpacity.removeValue(forKey:layer.id)
                    var guide:Layer?
                    if let parentID = layer.parentID, let pi = layerIndex[parentID] {
                        let parent = project.layers[pi]
                        if parent.kind == .group, parent.tags.contains(CurveParticles.groupTag),
                           parent.childIDs.count <= 9, parent.childIDs.contains(layer.id) {
                            for id in parent.childIDs {
                                guard let gi = layerIndex[id] else { continue }
                                let candidate = project.layers[gi]
                                if candidate.kind == .vector && candidate.parentID == parentID &&
                                   candidate.tags.contains(CurveParticles.guideTag) {
                                    guide = candidate; break
                                }
                            }
                        }
                    }
                    particleTransforms[layer.id] = curve.instances(layer:layer,animation:a,guide:guide,
                        clock:project.frameClock,at:t,cache:&sampledCurveGuides)
                    continue
                }
                var rng = SeededRandom(seed: ps.seed)
                var out: [ParticleInstance] = []
                let fixed = ps.scatterPoints ?? []
                // Painted scatter replaces the procedural count; never
                // allocate for the dormant value stored by an older preset.
                let instances = fixed.isEmpty ? max(1, ps.count) : fixed.count
                out.reserveCapacity(instances)
                let wander: Double = (ps.drift.x == 0 && ps.drift.y == 0) ? (ps.kind == "fireflies" ? 70 : 0) : 0
                for idx in 0..<instances {
                    let bx = fixed.isEmpty ? rng.next() * ps.areaW : fixed[idx].x
                    let by = fixed.isEmpty ? rng.next() * ps.areaH : fixed[idx].y
                    let sz = rng.range(ps.sizeMin, ps.sizeMax)
                    let ph = rng.next() * 360, tw = rng.next()
                    func wrap(_ v: Double, _ m: Double) -> Double { let r = v.truncatingRemainder(dividingBy: m); return r < 0 ? r + m : r }
                    var px = wrap(bx + ps.drift.x * t, ps.areaW), py = wrap(by + ps.drift.y * t, ps.areaH)
                    if wander > 0 {
                        px = wrap(px + sin(t * 1.7 + ph * Angle.deg2rad) * wander, ps.areaW)
                        py = wrap(py + cos(t * 1.3 + ph * Angle.deg2rad) * wander, ps.areaH)
                    }
                    let tf = AffineTransform.translation(Vec2(px, py))
                        * AffineTransform.rotation(radians: (ph + ps.spin * t) * Angle.deg2rad)
                        * AffineTransform.scale(sz, sz)
                    let opacity = ps.twinkle ? 0.5 + 0.5 * sin(2 * .pi * (0.9 * tw * t + tw)) : 1
                    out.append(ParticleInstance(transform: tf, opacity: opacity))
                }
                particleTransforms[layer.id] = out
            }
        }
        // Groups carry their children: a group's (or switch's) own transform is composed in front of each descendant's.
        // Never compose an ancestor whose own parents were already composed.
        // The result must be independent of source/host layer array order.
        let localTransforms = layerTransform
        for pair in switchPairs {
            guard let a = layerIndex[pair.from], let b = layerIndex[pair.to],
                  let ma = localTransforms[pair.from], let mb = localTransforms[pair.to],
                  !inactiveRigLayers.contains(pair.from), !inactiveRigLayers.contains(pair.to),
                  abs((layerOpacity[pair.from] ?? 0) - (layerOpacity[pair.to] ?? 0)) <= 1e-9,
                  let art = VectorSwitchInterpolation.drawing(from:project.layers[a], to:project.layers[b],
                                relativeA:ma, relativeB:mb, at:rayTime, phase:pair.phase) else { continue }
            switchDrawings[pair.from] = art
        }
        for layer in project.layers where layer.parentID != nil {
            var chain: [AffineTransform] = []
            var seen = Set<UUID>()
            var cur: Layer? = layer
            var combined = AffineTransform.identity
            var cycle = false
            while let l = cur, let pid = l.parentID {
                if seen.contains(pid) { cycle = true; break }
                seen.insert(pid)
                guard let parent = layerAt(pid) else { break }
                if inactiveRigLayers.contains(pid) { inactiveRigLayers.insert(layer.id) }
                chain.append(localTransforms[parent.id] ?? .identity)
                cur = parent
            }
            if !cycle {
                for m in chain.reversed() { combined = combined * m }
                layerTransform[layer.id] = combined * (layerTransform[layer.id] ?? .identity)
            }
        }
        if project.layers.contains(where: { $0.pathFollow != nil }) { resolvePathFollows(localTransforms) }
        // The clipping path comes from the original posed owner by UUID. In addition, carry
        // the editable material itself with the owner's rigid frame. Strip the common parent
        // placement exactly once (including inherited shear/mirror), before camera projection.
        for row in project.layers where row.followsMaterialSurface == true {
            guard let owner=LiveMaterialLink.source(of:row,lookup:layerAt),
                  let common=owner.parentID, let parent=layerTransform[common],
                  var surface=layerTransform[owner.id], let paint=layerTransform[row.id],
                  abs(parent.a*parent.d-parent.b*parent.c)>1e-10,
                  inheritedOpacity(owner)>0.000001 else {layerOpacity[row.id]=0;continue}
            if let bone=owner.boundBoneIDs.first {
                guard !inactiveBoneIDs.contains(bone), boneWorld[bone] != nil else {layerOpacity[row.id]=0;continue}
                surface=surface * skinMatrix(forBone:bone) * (owner.rigidBindOffset ?? .identity)
            }
            let result=surface * parent.inverted * paint
            guard result.array.allSatisfy(\.isFinite) else {layerOpacity[row.id]=0;continue}
            layerTransform[row.id]=result
        }
        let cam = project.camera
        camera = Self.trackCamera(project,at:t)
        let d = SmartChannelTrack.sample(cam.smartChannels, rotations: dialRotations)
        if !d.isEmpty {
            camera.center += Vec2(d[.cameraX] ?? 0, d[.cameraY] ?? 0)
            if let change = d[.cameraZoom] { camera.zoom = max(0.01, min(100, camera.zoom + change)) }
        }
        // Lead and lag samples must remain in world space. Only the outer
        // pose applies the final lens, after solving the camera once.
        guard applySubjectCamera else { return }
        if let cue = cam.subjectCues?.first(where: { $0.start <= t && t < $0.end }),
           (cam.multiplane?.enabled != true || cue.tracksDepth == true),
           cue.numericOK, let resolved = subjectCamera(cue,baseline:camera) {
            camera = resolved
        }
        if let depth = DepthPlanes(project: project, center: camera.center, time: t, smart: d,
                                   worldTransforms: layerTransform, heldTime:frameTime) {
            depthPlanes = depth
            // Apply once, after ancestry and skinning, including stencil sources.
            for l in project.layers {
                guard let plane = depth[l.id], plane.projection != .identity else { continue }
                layerTransform[l.id] = plane.projection * (layerTransform[l.id] ?? .identity)
            }
        }
    }

    /// Stage-space camera targeting happens before any lens/view transform.
    /// Direct sampling is seekable: no previous-frame state can leak between
    /// export, rewind and a newly opened project.
    private func subjectCamera(_ cue:SubjectCameraCue,baseline:CameraState) -> CameraState? {
        let w = project.canvasWidth, h = project.canvasHeight
        guard w.isFinite,h.isFinite,w>1,h>1,baseline.zoom.isFinite,baseline.zoom>0,
              (1...8).contains(cue.targets.count) else { return nil }
        let wanted = Set(cue.targets)
        var ids = Set<UUID>()
        for l in project.layers where l.isRenderable && l.kind != .particle {
            var parent: Layer? = l, hops = 0
            while let ancestor = parent, hops <= 64 {
                if wanted.contains(ancestor.id) { ids.insert(l.id); break }
                parent = ancestor.parentID.flatMap { layerAt($0) }; hops += 1
            }
            if ids.count > 128 { return nil }
        }
        let ordered = project.layers.filter { ids.contains($0.id) }
        func boxes(_ pose:Pose) -> [SubjectFrustum.Box] {
            var visible = [SubjectFrustum.Box]()
            for l in ordered where pose.isVisible(l) && !pose.inactiveRigLayers.contains(l.id) {
                let xf = pose.layerTransform[l.id] ?? .identity
                let b:Rect
                if l.kind == .vector, let sample = VectorPointPose(layer:l,pose:pose) { b = sample.canvas.bounds }
                else {
                    let raw = l.bounds
                    guard !raw.isEmpty else { continue }
                    let rectCorners = [Vec2(raw.minX,raw.minY),Vec2(raw.maxX,raw.minY),
                                       Vec2(raw.minX,raw.maxY),Vec2(raw.maxX,raw.maxY)]
                    let weights: [AffineTransform]
                    if l.boundBoneIDs.count == 1, let bone = l.boundBoneIDs.first {
                        // Match the rigid image renderer and Agent's geometry
                        // witness: the authored inverse is local, after skin.
                        weights = [pose.skinMatrix(forBone:bone) * (l.rigidBindOffset ?? .identity)]
                    } else {
                        weights = l.boundBoneIDs.isEmpty ? [.identity] : l.boundBoneIDs.prefix(16).map { pose.skinMatrix(forBone:$0) }
                    }
                    b = Rect.bounding(points:weights.flatMap { skin in rectCorners.map { (xf*skin).apply($0) } })
                }
                guard [b.minX,b.minY,b.maxX,b.maxY].allSatisfy({ $0.isFinite && abs($0)<1e8 }) else { continue }
                visible.append((l.id,b))
            }
            return visible
        }
        func bounds(_ pose:Pose) -> Rect? {
            boxes(pose).reduce(nil as Rect?) { result, item in result?.union(item.rect) ?? item.rect }
        }
        func transition(_ next:CameraState) -> CameraState {
            let seconds = min(cue.blend,(cue.end-cue.start)/2)
            let u = seconds > 0 ? min(1,max(0,min(time-cue.start,cue.end-time)/seconds)) : 1
            let ease = u*u*(3-2*u)
            return CameraState(zoom:baseline.zoom+(next.zoom-baseline.zoom)*ease,
                               center:baseline.center+(next.center-baseline.center)*ease)
        }
        if project.camera.multiplane?.enabled == true || cue.motion != nil {
            guard let current = SubjectFrustum(project:project,time:time,boxes:boxes(self),rotations:dialRotations) else { return nil }
            func sample(_ t: Double) -> SubjectFrustum? {
                guard t != time else { return nil }
                let raw = Pose(project:project,time:t,applySubjectCamera:false)
                return SubjectFrustum(project:project,time:t,boxes:boxes(raw),rotations:raw.dialRotations)
            }
            // Do not borrow the next shot's switch/visibility key, even if
            // its nearest-frame tolerance extends just before the cut.
            let last = max(time,cue.end - 1/max(1,project.frameRate))
            let lead = sample(min(last,time+cue.lookAhead))
            let lag = sample(max(cue.start,time-cue.smooth))
            let half = Vec2(w,h)*(0.5-cue.margin)
            return current.solve(cue:cue,baseline:baseline,half:half,lead:lead,lag:lag,time:time).map(transition)
        }
        guard let current = bounds(self) else { return nil }
        var target = current.center
        var lookBox = current
        if cue.lookAhead > 0 {
            let future = min(cue.end.nextDown,time+cue.lookAhead)
            if future > time, let next = bounds(Pose(project:project,time:future,applySubjectCamera:false)) {
                target += (next.center-current.center)*0.5
                lookBox = lookBox.union(next)
            }
        }
        if cue.smooth > 0 {
            let lag = max(cue.start,time-cue.smooth)
            if lag < time, let previous = bounds(Pose(project:project,time:lag,applySubjectCamera:false)) {
                let smoothing = (previous.center-current.center)*0.30
                target += smoothing
                if cue.mode == .pan { lookBox = lookBox.union(current.offsetBy(smoothing)) }
            }
        }

        let inside = 1-2*cue.margin
        var nextZoom = baseline.zoom
        if cue.mode == .frame {
            // Fit actual bounds around the selected optical centre. Looking
            // ahead widens the shot so neither today's nor the lead box clips.
            let width = 2*max(abs(target.x-lookBox.minX),abs(lookBox.maxX-target.x))
            let height = 2*max(abs(target.y-lookBox.minY),abs(lookBox.maxY-target.y))
            nextZoom = min(6,max(0.075,min(w*inside/max(1,width),h*inside/max(1,height))))
        } else {
            // Pan only. Keep the authored camera inside the legal dead zone
            // while the subject remains in frame. A too-large target still centres.
            let halfW = w*inside/(2*baseline.zoom), halfH = h*inside/(2*baseline.zoom)
            let left = lookBox.maxX-halfW, right = lookBox.minX+halfW
            let top = lookBox.maxY-halfH, bottom = lookBox.minY+halfH
            target = Vec2(left<=right ? min(right,max(left,baseline.center.x)) : target.x,
                          top<=bottom ? min(bottom,max(top,baseline.center.y)) : target.y)
        }
        return transition(CameraState(zoom:nextZoom,center:target))
    }

    // MARK: Layers

    /// O(1) layer lookup by id.
    public func layerAt(_ id: UUID) -> Layer? {
        layerIndex[id].map { project.layers[$0] }
    }

    public func effectiveOpacity(_ layer: Layer) -> Double {
        // A resolved member-mask source may be matte-only for this draw.
        // It still supplies stencilOpacity from the original authored track.
        guard layer.visible else { return 0 }
        let o = inheritedOpacity(layer)
        if let patch = layer.jointPatch {
            // Defensive check on legacy, copied, or hand-edited documents:
            // never expose the raw disc without its original stencil.
            guard layer.maskLayerID == patch.source, layer.boundBoneIDs == [patch.bone],
                  boneWorld[patch.bone] != nil, let source = layerAt(patch.source),
                  source.id != layer.id, source.jointPatch == nil, source.kind == .vector,
                  source.maskLayerID == nil, source.art?.isEmpty == false, !source.effectSettings.isActive,
                  (source.blendMode ?? .normal) == .normal, inheritedOpacity(source) >= 0.999
            else { return 0 }
            if patch.liveFill == true {
                guard JointFill.supports(source), layer.art?.shapes.count == 1,
                      layer.maskStack == nil, layer.bindingMode == .rigid,
                      depthPlanes?[source.id]?.distance == depthPlanes?[layer.id]?.distance,
                      !inactiveBoneIDs.contains(patch.bone),
                      JointFill.relativeTransform(layer, source: source, pose: self) != nil else { return 0 }
            }
        }
        return o
    }

    private func inheritedOpacity(_ layer: Layer) -> Double {
        var o = layerOpacity[layer.id] ?? 0
        var cur = layer
        var seen = Set<UUID>()
        while let pid = cur.parentID, let pl = layerAt(pid), !seen.contains(pid) {
            seen.insert(pid)
            if pl.kind == .switchLayer, activeChild[pid] != cur.id { return 0 }
            o *= layerOpacity[pid] ?? 0
            cur = pl
        }
        return o
    }

    public func isVisible(_ layer: Layer) -> Bool { layer.isRenderable && effectiveOpacity(layer) > 0.001 }

    /// Switch-layer child currently shown (nil if layer is not a switch).
    public func activeSwitchChild(_ layer: Layer) -> Layer? {
        guard layer.kind == .switchLayer, let id = activeChild[layer.id] else { return nil }
        return project.layer(id)
    }

    // MARK: Bones

    public func skinMatrix(forBone id: UUID) -> AffineTransform {
        if inactiveBoneIDs.contains(id) { return .identity }
        let w = boneWorld[id] ?? .identity
        let inv = (boneRest[id] ?? .identity).inverted
        return w * inv
    }
    public func boneHead(_ b: Bone) -> Vec2 { (boneWorld[b.id] ?? .identity).apply(.zero) }
    public func boneTail(_ b: Bone) -> Vec2 { (boneWorld[b.id] ?? .identity).apply(Vec2(b.length, 0)) }
    public func boneWorldAngle(_ b: Bone) -> Double { (boneWorld[b.id] ?? .identity).rotation }
    public func restHead(_ b: Bone) -> Vec2 { (boneRest[b.id] ?? .identity).apply(.zero) }
    public func restTail(_ b: Bone) -> Vec2 { (boneRest[b.id] ?? .identity).apply(Vec2(b.length, 0)) }

    /// Parent frame including the inverse bind chosen at the last cut.
    func parentBasis(of b: Bone) -> AffineTransform {
        if let key = b.parentCut(at: time) {
            return (key.parentID.flatMap { boneWorld[$0] } ?? .identity) * key.offset
        }
        guard let parent=b.parentID,let world=boneWorld[parent] else { return .identity }
        guard let scale=segmentLength[parent],scale != 1 else { return world }
        // Undo this segment's own axial scale around the child's *posed*
        // attachment. Preserve any ancestor scale, parent rotation and
        // transverse width, including changes made by actions or dials.
        let x=b.head.x
        let undo=AffineTransform(a:1/scale,b:0,c:0,d:1,tx:x-x/scale,ty:0)
        return world*undo
    }

    public func parentWorldAngle(of b: Bone) -> Double { parentBasis(of: b).rotation }

    func ikGoal(_ tip:Bone) -> Vec2? {
        guard !inactiveBoneIDs.contains(tip.id) else { return nil }
        return tip.ikGoal(at:time) { id in inactiveBoneIDs.contains(id) ? nil : boneWorld[id]?.apply(.zero) }
    }

    /// Hit test: nearest bone segment within tolerance (world units).
    public func hitBone(at p: Vec2, tolerance: Double) -> Bone? {
        // At a solved tip the handle and endpoint coincide. Give the
        // handle the centre of its visible grip, not the entire segment.
        var handles = Set<UUID>()
        for b in project.bones where b.ikChain != nil && !inactiveBoneIDs.contains(b.id) {
            handles.formUnion(b.ikTargets(at:time).map(\.id))
        }
        if !handles.isEmpty {
            let active = project.bones.filter { handles.contains($0.id) && !inactiveBoneIDs.contains($0.id) && !$0.tags.contains("rig:editor-hidden") }
            if let h = active.min(by: { p.distance(to: boneHead($0)) < p.distance(to: boneHead($1)) }),
               p.distance(to: boneHead(h)) <= tolerance * 0.65 { return h }
        }
        var best: (Bone, Double)?
        for b in project.bones where !inactiveBoneIDs.contains(b.id) && !b.tags.contains("local-rig:anchor") && !b.tags.contains("rig:editor-hidden") {
            let d = p.distanceToSegment(boneHead(b), boneTail(b))
            if d <= tolerance && (best == nil || d < best!.1) { best = (b, d) }
        }
        return best?.0
    }
}

/// Work in the *unprojected* stage. With the camera pivot at C, a point P
/// projects to H(P - C) relative to the view centre, for either the affine
/// lens or a pinhole (including eye shift). Calibrate H once with C = 0.
/// Never fold the depth transform into the artwork or the authored tracks.
private struct SubjectFrustum {
    typealias Box = (id: UUID, rect: Rect)
    private struct Sheet {
        let rect: Rect
        let x, y, w: SIMD3<Double>
        let aim: Rect
        let scale: Double
    }
    private var sheets: [Sheet] = []

    init?(project: Project, time: Double, boxes: [Box], rotations: [UUID:Double]) {
        guard !boxes.isEmpty else { return nil }
        if project.camera.multiplane?.enabled != true {
            sheets = boxes.map { Sheet(rect:$0.rect,x:SIMD3(1,0,0),y:SIMD3(0,1,0),w:SIMD3(0,0,1),aim:$0.rect,scale:1) }
            return
        }
        // Each stereo render must choose the SAME camera. Solve for the union
        // of the two frusta, not the centre eye or each view independently.
        var views = [project]
        if project.camera.multiplane?.stereo != nil {
            guard let l = try? project.stereoView(.left), let r = try? project.stereoView(.right) else { return nil }
            views = [l,r]
        }
        // Lead, lag and both eyes use the solved drivers of that exact time.
        let smart = SmartChannelTrack.sample(project.camera.smartChannels, rotations:rotations)
        for view in views {
            guard let depth = DepthPlanes(project:view,center:.zero,time:time,smart:smart) else { return nil }
            for box in boxes {
                guard let plane = depth[box.id] else { return nil }
                if let pin = plane.pinhole {
                    // Cannot centre a sheet behind the camera or edge-on.
                    guard let reticle = pin.unproject(.zero), abs(reticle.x) < 1e8, abs(reticle.y) < 1e8,
                          let frame = depth.frame else { return nil }
                    let z = pin.w.x*reticle.x + pin.w.y*reticle.y + pin.w.z
                    let scale = frame.focalPixels * frame.metresPerPixel / z
                    guard scale.isFinite && scale > 0 else { return nil }
                    sheets.append(Sheet(rect:box.rect,x:pin.x,y:pin.y,w:pin.w,
                                        aim:box.rect.offsetBy(-reticle),scale:scale))
                } else {
                    let k = plane.magnification, d = plane.projection.translation
                    sheets.append(Sheet(rect:box.rect,x:SIMD3(k,0,d.x),y:SIMD3(0,k,d.y),w:SIMD3(0,0,1),
                                        aim:box.rect.offsetBy(d/k),scale:k))
                }
            }
        }
    }

    /// Balance left and right (and top and bottom) in projected distance.
    /// A 5 m subject pulls the camera four times as hard as one at 20 m on
    /// a full-strength parallel lens. Perspective uses reticle magnification
    /// for the aim only; *coverage* is checked against exact rays below.
    var aim: Vec2 {
        func balance(_ x: Bool) -> Double {
            var lo = Double.infinity, hi = -Double.infinity
            for s in sheets {
                lo = min(lo, x ? s.aim.minX : s.aim.minY)
                hi = max(hi, x ? s.aim.maxX : s.aim.maxY)
            }
            for _ in 0..<42 {
                let c = (lo+hi)/2
                var a = -Double.infinity, b = -Double.infinity
                for s in sheets {
                    a = max(a, (c - (x ? s.aim.minX : s.aim.minY)) * s.scale)
                    b = max(b, ((x ? s.aim.maxX : s.aim.maxY) - c) * s.scale)
                }
                if abs(a-b) < 1e-10 { return c }
                if a < b { lo = c } else { hi = c }
            }
            return (lo+hi)/2
        }
        return Vec2(balance(true),balance(false))
    }

    /// At fixed zoom every frustum wall is a half-plane in camera-pivot
    /// coordinates. Clip a convex polygon, then project the authored camera
    /// onto it. This is the exact minimal pan, including roll and tilt.
    private static func nearest(_ origin: Vec2, zoom: Double, half: Vec2,
                                samples: [Self]) -> Vec2? {
        let bound = 1e8
        var polygon = [Vec2(-bound,-bound),Vec2(bound,-bound),Vec2(bound,bound),Vec2(-bound,bound)]
        var fits = abs(origin.x) <= bound && abs(origin.y) <= bound
        func clip(_ row: SIMD3<Double>, _ box: Rect) -> Bool {
            guard var a = polygon.last else { return false }
            // row.(P-C,1) <= 0 for all P; a linear form takes its maximum
            // at a known corner, not necessarily the same one on each wall.
            let x = row.x >= 0 ? box.maxX : box.minX
            let y = row.y >= 0 ? box.maxY : box.minY
            let rhs = row.x*x + row.y*y + row.z
            func gap(_ p: Vec2) -> Double { row.x*p.x + row.y*p.y - rhs }
            if gap(origin) < -1e-9 { fits = false }
            var u = gap(a), next = [Vec2]()
            for b in polygon {
                let v = gap(b)
                if (u >= 0) != (v >= 0) { next.append(a.lerp(b,u/(u-v))) }
                if v >= 0 { next.append(b) }
                a = b; u = v
            }
            polygon = next
            return !polygon.isEmpty
        }
        for sample in samples {
            for s in sample.sheets {
                let x = s.x * zoom, y = s.y * zoom, w = s.w
                guard clip(SIMD3(0,0,PlaneHomography.near+1e-7)-w,s.rect),
                      clip(x-w*half.x,s.rect),clip(-x-w*half.x,s.rect),
                      clip(y-w*half.y,s.rect),clip(-y-w*half.y,s.rect) else { return nil }
            }
        }
        if fits { return origin }
        guard var a = polygon.last else { return nil }
        var best = a
        for b in polygon {
            let edge = b-a
            let t = max(0,min(1,(origin-a).dot(edge)/max(1e-20,edge.dot(edge))))
            let q = a + edge*t
            if q.distance(to:origin) < best.distance(to:origin) { best = q }
            a = b
        }
        return best
    }

    /// Projecting the corners bounds the entire rectangle once all are in
    /// front of the near plane (the homography maps the edges to lines).
    func solve(cue: SubjectCameraCue, baseline: CameraState, half: Vec2,
               lead: Self?, lag: Self?, time: Double) -> CameraState? {
        let now = aim
        var goal = now, samples = [self]
        if let lead { goal += (lead.aim-now)*0.5; samples.append(lead) }
        if let lag {
            let shift = (lag.aim-now)*0.30
            goal += shift
            if cue.mode == .pan {
                // Smooth the trailing edge without dragging an already
                // well-framed shot out of its dead zone.
                var shifted = self
                shifted.sheets = sheets.map { s in
                    Sheet(rect:s.rect.offsetBy(shift),x:s.x,y:s.y,w:s.w,aim:s.aim.offsetBy(shift),scale:s.scale)
                }
                samples.append(shifted)
            }
        }
        guard abs(goal.x) < 1e8,abs(goal.y) < 1e8 else { return nil }
        // Leave headroom for the preset so shake never pumps the lens.
        // Clamp the proposed move against the full gate, including both eyes.
        let style = cue.motion ?? .steady
        let reserve = min(half.x,half.y) * (style == .impact ? 0.11 : (style == .handheld ? 0.045 : 0))
        func applyMotion(_ c: Vec2, _ zoom: Double, _ coverage: [Self]) -> CameraState {
            guard reserve > 0 else { return CameraState(zoom:zoom,center:c) }
            let scale = sheets.map(\.scale).max() ?? 1
            let shift = style.displacement(time-cue.start,duration:cue.end-cue.start) * (reserve / (scale*zoom))
            let centre = Self.nearest(c+shift,zoom:zoom,half:half,samples:coverage) ?? c
            return CameraState(zoom:zoom,center:centre)
        }
        if cue.mode == .pan {
            if let c = Self.nearest(baseline.center,zoom:baseline.zoom,half:half,samples:samples) {
                return applyMotion(c,baseline.zoom,samples)
            }
            if let c = Self.nearest(baseline.center,zoom:baseline.zoom,half:half,samples:[self]) {
                return applyMotion(c,baseline.zoom,[self])
            }
            // Subject too large for fixed zoom: prioritise its current
            // centre. Never zoom out in a pan-only shot.
            guard let c = Self.nearest(now,zoom:0.075,half:half,samples:[self]) else { return nil }
            return CameraState(zoom:baseline.zoom,center:c)
        }
        // A future orbit may make simultaneous framing impossible: never
        // sacrifice the current subject to put tomorrow's subject in shot.
        if let fit = Self.nearest(goal,zoom:0.075,half:half,samples:samples) {
            goal = fit
        } else {
            samples = [self]
            guard let fit = Self.nearest(now,zoom:0.075,half:half,samples:samples) else { return nil }
            goal = fit
        }
        var zoom = 6.0
        for sample in samples {
            for s in sample.sheets {
                for x in [s.rect.minX-goal.x,s.rect.maxX-goal.x] {
                    for y in [s.rect.minY-goal.y,s.rect.maxY-goal.y] {
                        func dot(_ r: SIMD3<Double>) -> Double { r.x*x + r.y*y + r.z }
                        let z = dot(s.w)
                        guard z >= PlaneHomography.near else { return nil }
                        zoom = min(zoom,(half.x-reserve)*z/max(1e-12,abs(dot(s.x))),(half.y-reserve)*z/max(1e-12,abs(dot(s.y))))
                    }
                }
            }
        }
        return applyMotion(goal,max(0.075,zoom),samples)
    }
}

// MARK: - Skinned mesh

public struct SkinVertex: Hashable {
    public var position: Vec2
    public var uv: Vec2
    public var boneIndex: [Int]
    public var boneWeight: [Double]
}

public struct SkinMesh: Hashable {
    public var vertices: [SkinVertex]
    public var indices: [UInt32]
    public var isEmpty: Bool { vertices.isEmpty || indices.isEmpty }
}

public enum MeshBuilder {
    /// Row-major grid; vertex index = r * (columns + 1) + c.
    public static func grid(bounds: Rect, columns: Int, rows: Int) -> (positions: [Vec2], uvs: [Vec2], indices: [UInt32]) {
        let cols = max(1, columns), rws = max(1, rows)
        var positions: [Vec2] = [], uvs: [Vec2] = [], indices: [UInt32] = []
        for r in 0...rws {
            for c in 0...cols {
                let u = Double(c) / Double(cols), v = Double(r) / Double(rws)
                positions.append(Vec2(bounds.minX + bounds.width * u, bounds.minY + bounds.height * v))
                uvs.append(Vec2(u, v))
            }
        }
        let stride = cols + 1
        for r in 0..<rws {
            for c in 0..<cols {
                let i0 = UInt32(r * stride + c), i1 = i0 + 1, i2 = i0 + UInt32(stride), i3 = i2 + 1
                indices.append(contentsOf: [i0, i2, i1, i1, i2, i3])
            }
        }
        return (positions, uvs, indices)
    }

    public static func cellCount(for size: Double, targetCell: Double) -> Int {
        guard size > 0 else { return 1 }
        return max(1, min(24, Int((size / max(1, targetCell)).rounded())))
    }

    public static func weights(for p: Vec2, bones: [UUID], mode: BindingMode, rest: [UUID: AffineTransform], lengths: [UUID: Double]) -> (idx: [Int], w: [Double]) {
        guard !bones.isEmpty else { return ([0, 0, 0, 0], [0, 0, 0, 0]) }
        if mode == .rigid || bones.count == 1 { return ([0, 0, 0, 0], [1, 0, 0, 0]) }
        var scored: [(Int, Double)] = []
        for (i, id) in bones.enumerated() {
            guard let m = rest[id] else { continue }
            let a = m.apply(.zero)
            let b = m.apply(Vec2(lengths[id] ?? 0, 0))
            let d = p.distanceToSegment(a, b)
            scored.append((i, 1 / pow(d + 10, 2.4)))
        }
        scored.sort { $0.1 > $1.1 }
        let top = Array(scored.prefix(4))
        let sum = top.reduce(0) { $0 + $1.1 }
        var idx = [0, 0, 0, 0], w = [0.0, 0, 0, 0]
        guard sum > 0 else { return (idx, w) }
        for (k, s) in top.enumerated() { idx[k] = s.0; w[k] = s.1 / sum }
        return (idx, w)
    }

    public static func build(bounds: Rect, columns: Int, rows: Int, bones: [UUID], mode: BindingMode,
                             rest: [UUID: AffineTransform], lengths: [UUID: Double], targetCell: Double? = nil,
                             overrides: [Int: [UUID: Double]]? = nil) -> SkinMesh {
        var cols = columns, rws = rows
        if let cell = targetCell {
            cols = cellCount(for: bounds.width, targetCell: cell)
            rws = cellCount(for: bounds.height, targetCell: cell)
        }
        let g = grid(bounds: bounds, columns: cols, rows: rws)
        var verts: [SkinVertex] = []
        verts.reserveCapacity(g.positions.count)
        for (i, p) in g.positions.enumerated() {
            var w = weights(for: p, bones: bones, mode: mode, rest: rest, lengths: lengths)
            if let over = overrides?[i], !bones.isEmpty {
                // Painted weights: map bone → palette slot, keep the four strongest, normalise.
                var slots: [(Int, Double)] = []
                for (bid, v) in over { if let slot = bones.firstIndex(of: bid), v > 1e-6 { slots.append((slot, v)) } }
                let sum = slots.reduce(0) { $0 + $1.1 }
                if sum > 1e-6 {
                    slots.sort { $0.1 > $1.1 }
                    let top = Array(slots.prefix(4))
                    var idx = [0, 0, 0, 0], wts = [0.0, 0, 0, 0]
                    for (k, s) in top.enumerated() { idx[k] = s.0; wts[k] = s.1 / sum }
                    w = (idx, wts)
                }
            }
            verts.append(SkinVertex(position: p, uv: g.uvs[i], boneIndex: w.idx, boneWeight: w.w))
        }
        return SkinMesh(vertices: verts, indices: g.indices)
    }

    /// Register rest-bone endpoints. With a single independent axis only
    /// uniform scaling is identifiable. Two well-separated directions can
    /// also prove a change of aspect ratio in the original drawing's axes.
    private static func paintRegistration(_ bones:[UUID],mapping:[UUID:UUID],in project:Project,
                                          rest:[UUID:AffineTransform]) -> AffineTransform? {
        struct Pair {
            let source:Vec2, dest:Vec2, axis:Vec2, mapped:Vec2
        }
        var pairs = [Pair]()
        for id in bones {
            guard let other = mapping[id],let a = rest[id],let b = rest[other],
                  let length = project.bone(id)?.length,length > 1e-6,
                  let next = project.bone(other)?.length,next > 1e-6 else { return nil }
            pairs.append(Pair(source:a.translation,dest:b.translation,
                              axis:a.applyVector(Vec2(length,0)),mapped:b.applyVector(Vec2(next,0))))
        }
        guard let first = pairs.first else { return nil }
        func matches(_ m:AffineTransform) -> Bool {
            pairs.allSatisfy {
                m.apply($0.dest).distance(to:$0.source) <= 1e-6 &&
                    m.applyVector($0.mapped).distance(to:$0.axis) <= 1e-6 &&
                    m.applyVector($0.mapped).normalized.distance(to:$0.axis.normalized) <= 1e-7
            }
        }
        func basis(_ origin:Vec2,_ x:Vec2,_ y:Vec2) -> AffineTransform {
            AffineTransform(a:x.x,b:x.y,c:y.x,d:y.y,tx:origin.x,ty:origin.y)
        }
        let uniform = basis(first.source,first.axis,first.axis.perpendicular) *
            basis(first.dest,first.mapped,first.mapped.perpendicular).inverted
        if matches(uniform) { return uniform }
        for pair in pairs.dropFirst() {
            guard abs(first.axis.normalized.perpendicular.dot(pair.axis.normalized)) > 0.05,
                  abs(first.mapped.normalized.perpendicular.dot(pair.mapped.normalized)) > 0.05 else { continue }
            let src = basis(first.source,first.axis,pair.axis)
            let dst = basis(first.dest,first.mapped,pair.mapped)
            let forward = dst * src.inverted
            let x = forward.applyVector(.unitX).normalized, y = forward.applyVector(.unitY).normalized
            // Reject reflections, shear and an individually reposed joint.
            guard abs(x.dot(y)) <= 1e-7,x.perpendicular.dot(y) > 0 else { return nil }
            let reverse = src * dst.inverted
            return matches(reverse) ? reverse : nil
        }
        return nil
    }

    /// Sample the original bone field in bind space on a different grid.
    /// Only triangles touching valid weight paint contribute overrides;
    /// otherwise the destination retains its own automatic weighting.
    static func transferPaint(from source:Layer,to target:Layer,in project:Project,boneMap:[UUID:UUID]? = nil) -> [Int:[UUID:Double]]? {
        guard source.id != target.id,source.kind == .vector,target.kind == .vector,
              source.bindingMode == .smooth,target.bindingMode == .smooth,
              let painted = source.weightOverrides,!painted.isEmpty else { return nil }
        let bones = source.skinBaseIDs, destination = target.skinBaseIDs
        let sourceSet = Set(bones), destinationSet = Set(destination)
        guard (2...60).contains(bones.count),sourceSet.count == bones.count,
              (2...60).contains(destination.count),destinationSet.count == destination.count else { return nil }
        let mapping = boneMap ?? Dictionary(uniqueKeysWithValues:bones.map { ($0,$0) })
        // A named closure with its type written out. Inside the longer guard
        // expression it used to be part of, the compiler gave up type-checking
        // (Xcode 26.3 and Swift 6.2.3 both), so no build of this file had passed.
        let ordinary: (Layer) -> Bool = { layer in
            !layer.hasPointRig && layer.pinOverlayCount == nil && layer.warpCage == nil &&
                layer.flexibleBoneCount == nil && layer.jointPatch == nil && layer.pointAnimation?.clothLayout == nil
        }
        guard Set(mapping.keys) == sourceSet,Set(mapping.values).count == bones.count,
              destinationSet.isSuperset(of:mapping.values),boneMap != nil || sourceSet == destinationSet,
              [source,target].allSatisfy(ordinary) else { return nil }
        let old = source.meshSpec(), new = target.meshSpec()
        guard !old.bounds.isEmpty,!new.bounds.isEmpty else { return nil }
        let rest = Pose(project:project,time:0).boneRest
        let lengths = Dictionary(uniqueKeysWithValues:bones.compactMap { id in project.bone(id).map { (id,$0.length) } })
        guard lengths.count == bones.count,bones.allSatisfy({ rest[$0] != nil }) else { return nil }
        let registration: AffineTransform
        if boneMap != nil {
            guard let fitted = paintRegistration(bones,mapping:mapping,in:project,rest:rest) else { return nil }
            registration = fitted
        } else { registration = .identity }
        func close(_ lhs:AffineTransform,_ rhs:AffineTransform) -> Bool {
            zip(lhs.array,rhs.array).allSatisfy { abs($0.0-$0.1) <= 1e-7 }
        }
        for (index,id) in bones.enumerated() {
            guard let mapped = mapping[id],let slot = destination.firstIndex(of:mapped) else { return nil }
            let lhs = source.bindInverse(slot:index) ?? .identity
            let rhs = target.bindInverse(slot:slot) ?? .identity
            if registration == .identity {
                guard lhs == rhs else { return nil }
            } else {
                guard close(lhs * registration,registration * rhs) else { return nil }
            }
        }
        let outputBones = bones.compactMap { mapping[$0] }
        let valid = painted.filter { index,row in
            (0..<((old.columns+1)*(old.rows+1))).contains(index) &&
                row.contains { id,w in bones.contains(id) && w.isFinite && w > 1e-6 }
        }
        guard !valid.isEmpty else { return nil }
        let mesh = build(bounds:old.bounds,columns:old.columns,rows:old.rows,bones:bones,mode:.smooth,
                         rest:rest,lengths:lengths,overrides:valid)
        let targetVertices = grid(bounds:new.bounds,columns:new.columns,rows:new.rows).positions
        var result = target.weightOverrides ?? [:]
        var count = 0
        // A rotated edge can land just outside the rectangle by roundoff.
        let domain = old.bounds.insetBy(-1e-8,-1e-8)
        for (index,vertex) in targetVertices.enumerated() {
            let point = registration.apply(vertex)
            guard domain.contains(point) else { continue }
            let triangle = triangle(at:point,bounds:old.bounds,columns:old.columns,rows:old.rows)
            guard triangle.contains(where:{ valid[$0.vertex] != nil && $0.factor > 1e-8 }) else { continue }
            var field = [Int:Double]()
            for (vertex,factor) in triangle where factor > 1e-8 {
                let v = mesh.vertices[vertex]
                let total = v.boneWeight.reduce(0,+)
                guard total > 1e-6 else { continue }
                for (slot,w) in zip(v.boneIndex,v.boneWeight) where w > 1e-6 {
                    field[slot,default:0] += w*factor/total
                }
            }
            let strongest = field.sorted { a,b in a.value == b.value ? a.key < b.key : a.value > b.value }.prefix(4)
            let total = strongest.reduce(0) { $0+$1.value }
            guard total > 1e-6 else { continue }
            result[index] = Dictionary(uniqueKeysWithValues:strongest.map { (outputBones[$0.key],$0.value/total) })
            count += 1
        }
        return count == 0 ? nil : result
    }

    static func triangle(at point:Vec2,bounds:Rect,columns:Int,rows:Int) -> [(vertex:Int,factor:Double)] {
        let x = min(1,max(0,(point.x-bounds.minX)/max(1e-6,bounds.width)))*Double(columns)
        let y = min(1,max(0,(point.y-bounds.minY)/max(1e-6,bounds.height)))*Double(rows)
        let col = min(columns-1,Int(x)), row = min(rows-1,Int(y))
        let a = x-Double(col), b = y-Double(row)
        let stride = columns+1, i = row*stride+col
        if a+b <= 1 { return [(i,1-a-b),(i+1,a),(i+stride,b)] }
        return [(i+1,1-b),(i+stride,1-a),(i+stride+1,a+b-1)]
    }

}


extension Project {
    /// Apply exactly one native weight-paint transfer. Both UI and prepared
    /// document edits use the same validation and atomic assignment.
    @discardableResult
    mutating func transferSkinPaint(from id:UUID,to target:UUID,boneMap:[UUID:UUID]? = nil) throws -> Int {
        guard let source = layer(id),let i = layerIndex(target),
              canEditLocalLayer(target),
              let paint = MeshBuilder.transferPaint(from:source,to:layers[i],in:self,boneMap:boneMap)
        else { throw WeightTransferError.incompatible }
        let old = layers[i].weightOverrides ?? [:]
        let changed = paint.reduce(0) { $0+(old[$1.key] == $1.value ? 0 : 1) }
        guard changed > 0 else { throw WeightTransferError.unchanged }
        var candidate = self
        candidate.layers[i].weightOverrides = paint
        try ProjectFile.validate(candidate)
        self = candidate
        return changed
    }
}

enum WeightTransferError: LocalizedError {
    case incompatible, unchanged

    var errorDescription: String? {
        switch self {
        case .incompatible: return "请选择涂刷区域能对齐的平滑蒙皮矢量层。不同骨架请逐一映射骨骼，可整体平移、旋转和缩放，横纵不同倍率需要两个独立骨向。"
        case .unchanged: return "目标网格已经使用这些权重。"
        }
    }
}

// MARK: - Live layer and group path constraints

private extension Pose {
    /// Recompose from immutable local transforms once in dependency order.
    /// Hidden guides remain controls. Source point keys, dial offsets, IK,
    /// skinning, Curvers and parent motion all precede stage-distance sampling.
    /// The camera, blur, stereo and depth projections all run afterwards.
    mutating func resolvePathFollows(_ locals: [UUID: AffineTransform]) {
        guard let order = PathFollow.order(project.layers) else { return }
        var guides = [UUID: VectorPointPose]()
        var rails = [UUID: [Int: GuidePath]]()
        for index in order {
            let layer = project.layers[index]
            let parent = layer.parentID.flatMap { layerTransform[$0] } ?? .identity
            let local = locals[layer.id] ?? .identity
            let authored = parent * local
            layerTransform[layer.id] = authored
            guard let f = layer.pathFollow, let g = layerAt(f.guide),
                  f.progress.modifier == nil, (1...8192).contains(f.progress.keys.count),
                  abs(f.offset) <= 360, abs(f.normal) <= 16_384 else { continue }
            if rails[g.id]?[f.shape] == nil {
                if guides[g.id] == nil { guides[g.id] = VectorPointPose(layer: g, pose: self) }
                guard let rail = guides[g.id]?.guidePath(shape: f.shape) else { continue }
                rails[g.id, default: [:]][f.shape] = rail
            }
            guard let rail = rails[g.id]?[f.shape] else { continue }
            let u = f.progress.value(at: time)
            guard u.isFinite, abs(u) <= 100 else { continue }
            let distance = (rail.closed ? u : min(1, max(0, u))) * rail.total
            let point = rail.along(distance)
            // A mirrored transfer group reflects the entire guided pose, not
            // just the rail. Side distance and orientation offset are signed
            // relative to the guide tangent. Both reverse under reflection.
            var sign = 1.0
            var cursor = layer.parentID
            while let id = cursor, let ancestor = layerAt(id) {
                if ancestor.tags.contains("animuse:branch-transform"), let m = locals[id],
                   m.a * m.d - m.b * m.c < 0 { sign = -sign }
                cursor = ancestor.parentID
            }
            let signedNormal = f.normal * sign
            let origin = point.position + point.direction.perpendicular * signedNormal
            let direction = point.direction * f.travelSign(at: time)
            // Keep parent-space XY as editable offsets, keyed scale, mirror
            // and authored rotation. Do not project the source through a lens
            // or rotate the parent's translation a second time.
            let anchor = origin + parent.applyVector(local.apply(layer.pivot) - layer.pivot)
            let angle = f.orientation ? direction.angle + f.offset * sign * Angle.deg2rad - parent.rotation : 0
            let frame = AffineTransform.translation(anchor) * AffineTransform.rotation(radians: angle)
                * AffineTransform.translation(-authored.apply(layer.pivot)) * authored
            guard frame.array.allSatisfy({ abs($0) <= 1e8 }) else { continue }
            if f.bend {
                guard abs(frame.a * frame.d - frame.b * frame.c) > 1e-10 else { continue }
                pathBends[layer.id] = PathBend(rail: rail, pivot: layer.pivot, frame: frame,
                                              inverse: frame.inverted, origin: origin, tangent: point.direction,
                                              distance: distance, normal: signedNormal)
            }
            layerTransform[layer.id] = frame
            pathSamples[layer.id] = PathSample(position: origin, direction: direction, distance: distance,
                                               length: rail.total, progress: u)
        }
    }
}

extension Pose {
    /// Opacity delivered to the surface containing this drawable. Ancestor
    /// switch visibility remains in effect, but an isolated group's opacity
    /// belongs only to the operation placing its completed surface.
    /// A source group is evaluated as a transparent standalone branch.
    /// The root eye and all ancestors above it are intentionally excluded.
    /// Subgroup attenuation is still applied exactly once at its own boundary.
    func compositeMatteOpacity(_ layer:Layer, within root:UUID, resolvedLayers:[UUID:Layer]) -> Double {
        if layer.id == root { return min(1,max(0,stencilOpacity[root] ?? 1)) }
        guard layer.visible, let own = layerOpacity[layer.id], own > 0 else { return 0 }
        var value = own, seen = Set([layer.id]), cursor = layer, isolated = false
        while let id = cursor.parentID, seen.insert(id).inserted, let parent = resolvedLayers[id] {
            if id == root { return min(1,max(0,value)) }
            guard parent.visible, let opacity = layerOpacity[id], opacity > 0 else { return 0 }
            if parent.kind == .switchLayer && activeChild[id] != cursor.id { return 0 }
            if parent.isolatedGroup == true { isolated = true }
            if !isolated { value *= opacity }
            cursor = parent
        }
        return 0
    }

    func compositeMatteOpacity(_ source:Layer) -> Double {
        min(1,max(0,stencilOpacity[source.id] ?? 1))
    }

    func compositeOpacity(_ layer: Layer) -> Double {
        guard effectiveOpacity(layer) > 0 else { return 0 }
        var value = layerOpacity[layer.id] ?? 0
        var cursor = layer, seen = Set([layer.id])
        while let id = cursor.parentID, seen.insert(id).inserted, let parent = layerAt(id) {
            if parent.isolatedGroup == true { break }
            value *= layerOpacity[id] ?? 0
            cursor = parent
        }
        return min(1,max(0,value))
    }
}

private struct CurveRailFrame: Hashable {
    let guide:UUID
    let frame:Int
}

// A rail is sampled in local space. Parent transforms and camera projections
// still run at the display/shutter clock, as for any other native layer.
private extension CurveParticles {
    func instances(layer:Layer, animation a:LayerAnimation, guide:Layer?, clock:FrameClock,
                   at time:Double, cache:inout [CurveRailFrame:GuidePath?]) -> [ParticleInstance] {
        guard let ps = layer.particle, valid(for:ps) else { return [] }
        // Keep the slot count stable even if a keyed guide collapses on a frame.
        // HTML playback indexes by frame * count; never shift the next frame.
        let blank = ParticleInstance(transform:.identity,opacity:0)
        guard let guide, let raw = Int(exactly:floor(max(0,time) * clock.rate + 1e-7)),
              raw <= Int(Int32.max), clock.numerator > 0 else { return Array(repeating:blank,count:ps.count) }
        let frame = raw - raw % recipe.interval
        let key = CurveRailFrame(guide:guide.id,frame:frame)
        let path:GuidePath?
        if let hit = cache[key] { path = hit }
        else {
            path = Self.path(guide,time:clock.seconds(frame))
            // Keep a sampled nil for collapsed rails. Very large older
            // projects may hold many full-sized rails, so cap temporary
            // retention; uncached rails still use the same evaluation.
            if cache.count < 16 { cache.updateValue(path,forKey:key) }
        }
        guard let path else { return Array(repeating:blank,count:ps.count) }
        let base = Vec2(a.x.value(at:0),a.y.value(at:0))
        return slots.map { ordinal -> ParticleInstance in
            let u = recipe.total == 1 ? 0.5 : Double(ordinal) / Double(path.closed ? recipe.total : recipe.total-1)
            let origin = path.sample(u)
            let localFrame = max(0,frame-ordinal*recipe.shift)
            let age = clock.seconds(recipe.lifetime == 0 ? localFrame : localFrame % recipe.lifetime)
            let offset = Vec2(a.x.value(at:age),a.y.value(at:age)) - base
            let world = origin.position + recipe.velocity * age + recipe.gravity * (0.5 * age * age)
            let angle = (a.rotation.value(at:age) + recipe.spin * age) * Angle.deg2rad
            let rotation = recipe.tangent ? origin.direction.angle : 0
            let m = AffineTransform.translation(world) * AffineTransform.rotation(radians:rotation)
                  * AffineTransform.translation(offset) * AffineTransform.rotation(radians:angle)
                  * AffineTransform.scale(a.scaleX.value(at:age),a.scaleY.value(at:age))
                  * AffineTransform.translation(-layer.pivot)
            let alpha = a.opacity.value(at:age)
            guard alpha.isFinite, [m.a,m.b,m.c,m.d,m.tx,m.ty].allSatisfy({ abs($0) < 1e12 }) else { return blank }
            return ParticleInstance(transform:m,opacity:max(0,min(1,alpha)))
        }
    }
}
