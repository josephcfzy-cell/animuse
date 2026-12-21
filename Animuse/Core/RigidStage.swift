import Foundation

/// A bake writes ordinary tracks, never a playback dependency. At a seam the
/// incoming easing is owned by the preceding key. Reuse the outgoing key's ID
/// and label; reject future keys instead of silently resampling authored work.
enum PhysicsKeys {
    enum Problem: LocalizedError {
        case window, occupied, driven, stale, unchanged, unstable
        var errorDescription: String? {
            switch self {
            case .window: return "请选择片内连续的 2–601 帧（从第 0 帧起算）。"
            case .occupied: return "将要写入的通道在起点之后已有关键帧。请从最后一个键开始，或先复制并清理该轨。"
            case .driven: return "请选择未绑定、未被动作、引用、修饰器或其他控制器驱动的可编辑通道。"
            case .stale: return "工程已更改，请重新预演。"
            case .unchanged: return "当前参数没有产生运动，未写入空白关键帧。"
            case .unstable: return "运动超出安全范围或接触未收敛，请降低速度、缩短区间或拉开物体。"
            }
        }
    }
    static func window(_ first: Int, _ last: Int, in p: Project) throws -> ClosedRange<Int> {
        guard first >= 0, last > first, last - first <= 600,
              (1...240).contains(p.fps), (0.0...86_400).contains(p.duration),
              let n = p.frameClock.count(seconds:p.duration), last < n else { throw Problem.window }
        return first...last
    }

    static func writable(_ track: Track, at start: Double) throws {
        // Terminal cycles and noise can affect held values even when no
        // later keys exist. Baking must not flatten that authoring.
        guard !track.isDiscrete, !track.isMuted, track.modifier == nil,
              track.keys.allSatisfy({ $0.motion == nil }) else { throw Problem.driven }
        guard track.keys.allSatisfy({ $0.time >= 0 && $0.time <= start + 1e-9 && $0.value.isFinite }),
              zip(track.keys,track.keys.dropFirst()).allSatisfy({ $0.time + 1e-9 < $1.time }) else { throw Problem.occupied }
    }

    static func append(_ values: [Double], to track: inout Track, first: Int, clock: FrameClock) {
        for (i,value) in values.enumerated() {
            let t = clock.seconds(first+i)
            if i == 0, let key = track.keys.last, abs(key.time-t) <= 1e-9 {
                var seam = Keyframe(id:key.id,time:t,value:value,easing:.linear)
                seam.editorialLabel = key.editorialLabel
                track.keys[track.keys.count-1] = seam
            } else {
                track.keys.append(Keyframe(time:t,value:value,easing:.linear))
            }
        }
    }
}

/// 2D stage with optional canvas walls. Shapes are explicit collision proxies of the transformed
/// artwork bounds, not alpha contours or polygons. Contacts transfer normal
/// momentum with Coulomb friction and optional disk/rectangular angular impulses. All lengths are
/// stage pixels, all velocities px/s, positive Y is down.
enum RigidStage {
    enum Proxy: String, CaseIterable {
        case circle, box, orientedBox, rotatingBox
        var allowsSpin:Bool { self == .circle || self == .rotatingBox }
        var title:String {
            switch self {
            case .circle: return "圆形"
            case .box: return "轴对齐矩形"
            case .orientedBox: return "定向矩形"
            case .rotatingBox: return "旋转矩形"
            }
        }
    }
    struct Body: Equatable, Identifiable {
        var id: UUID
        var proxy: Proxy = .circle
        var mass: Double = 1
        var velocity: Vec2 = .zero
        /// Signed initial angular velocity in degrees/sec (clockwise in Y-down).
        /// Only a movable disk or explicit rotating rectangle has angular freedom.
        var spin: Double = 0
        /// A prescribed, purely translating obstacle with zero inverse mass.
        var followsKeys = false
        var valid:Bool {
            (!followsKeys || (mass == 0 && proxy != .rotatingBox)) &&
            (mass == 0 ? velocity == .zero && spin == 0 : (0.1...100).contains(mass)) &&
            abs(velocity.x) <= 4096 && abs(velocity.y) <= 4096 &&
            abs(spin) <= 3600 && (proxy.allowsSpin || spin == 0)
        }
    }
    enum Boundary: String, CaseIterable {
        case closed, floor, open
        var title: String {
            switch self {
            case .closed: return "四边封闭"
            case .floor: return "仅地面"
            case .open: return "开放舞台"
            }
        }
        var hasFloor: Bool { self != .open }
        var hasSides: Bool { self == .closed }
    }
    /// The two endpoints are the first two bodies in *selection* order, not
    /// the first two in the document. The span comes from the start pose.
    enum Link: String, CaseIterable {
        case free = "", rod, rope
        var title: String {
            switch self {
            case .free: return "不连接"
            case .rod: return "定长杆"
            case .rope: return "限长绳"
            }
        }
    }
    struct Settings: Equatable {
        var first = 0
        var last = 47
        var wind = 0.0
        var gravity = 600.0
        var restitution = 0.65
        var friction = 0.2
        var bodies = [Body]()
        var rolling = false
        var boundary: Boundary = .closed
        var link: Link = .free
        var valid:Bool {
            first >= 0 && first < last && last-first <= 600 &&
            abs(wind) <= 4096 && abs(gravity) <= 4096 &&
            (0...1).contains(restitution) && (0...1).contains(friction) &&
            (1...12).contains(bodies.count) && bodies.allSatisfy(\.valid) &&
            bodies.contains(where: { $0.mass > 0 }) && Set(bodies.map(\.id)).count == bodies.count &&
            (rolling || bodies.allSatisfy { $0.spin == 0 }) &&
            bodies.filter(\.followsKeys).count <= 1 &&
            (link == .free || (bodies.count >= 2 && bodies.prefix(2).contains { $0.mass > 0 } &&
                              !bodies.contains(where:\.followsKeys)))
        }
    }
    enum Problem: LocalizedError {
        case settings, layer, extent, overlap, keyedObstacle, prescribedOverlap
        var errorDescription: String? {
            switch self {
            case .settings: return "请选择 1–12 个不同物体，至少一个可动；固定物体的质量和速度应为 0。"
            case .layer: return "只支持根级矢量、图片或文字层，不能有变形、深度、绑定、运动约束或时变旋转缩放。"
            case .extent: return "碰撞体宽高至少 4 px，起始位置不得穿过启用的边界；圆形直径取包围框长边。"
            case .overlap: return "碰撞体起始位置重叠。请分开图层或改用矩形包围框。"
            case .keyedObstacle: return "随键障碍需要独立根层及整帧线性 XY 位移；不支持隐藏、引用或其他驱动。区间内至少移动一次，速度各轴不超过 4096 px/s。"
            case .prescribedOverlap: return "随键障碍的包围盒路径与其他固定障碍相交，模拟不会改写已指定的路径。"
            }
        }
    }
    /// Scalar sum of contact impulse magnitudes for one movable proxy
    /// over one output-frame interval, divided by the interval duration.
    /// This is not a net vector, a substep peak, or a calibrated force in N.
    struct ContactLoad {
        let layerID: UUID
        let frame: Int
        let value: Double
    }
    struct Report {
        let moving: Int
        let frames: Int
        let impacts: Int
        let firstImpact: Int?
        let steps: Int
        let rotationKeys: Int
        let peakNormalLoad: ContactLoad?
        let peakFrictionLoad: ContactLoad?
        var jointSummary = ""
        var prescribedSummary = ""
        var summary: String {
            func load(_ peak:ContactLoad?) -> String {
                guard let peak else { return "0" }
                return String(format:"%.2f",peak.value) + " @F\(peak.frame)"
            }
            return "\(moving) 层 × \(frames) 帧 · \(moving*frames*2) 个 XY 采样键" +
            (rotationKeys > 0 ? " · \(rotationKeys) 个旋转键" : "") +
            " · \(impacts) 次碰撞冲量" + jointSummary + prescribedSummary +
            " · 帧均接触载荷峰值（质量单位·px/s²）：法向 \(load(peakNormalLoad)) / 摩擦 \(load(peakFrictionLoad))"
        }
    }
    private struct Item {
        var index: Int
        var circle: Bool
        var invMass: Double
        var half: Vec2
        // Preserve the fixed-angle and legacy AABB modes. Only an explicit
        // rotatingBox with angular solving enabled updates its basis.
        var axis: Vec2 = .unitX
        var rotatingBox = false
        var angular = false
        var invInertia:Double {
            guard angular, invMass > 0 else { return 0 }
            // Uniform disk or rectangle, around the artwork bounds centre.
            return circle ? 2*invMass/(half.x*half.x) :
                3*invMass/(half.x*half.x+half.y*half.y)
        }
        // Range of tangential coordinates on the support face (one
        // corner for a general direction, an interval for a face).
        func support(_ normal:Vec2,_ tangent:Vec2) -> (Double,Double) {
            if circle {
                let v = (center+normal*half.x).dot(tangent)
                return (v,v)
            }
            let x = normal.dot(axis), y = normal.dot(side)
            let fixedX = abs(x) > 1e-9 ? (x < 0 ? -half.x : half.x) : 0
            let fixedY = abs(y) > 1e-9 ? (y < 0 ? -half.y : half.y) : 0
            let middle = (center+axis*fixedX+side*fixedY).dot(tangent)
            let span = (abs(x) <= 1e-9 ? half.x*abs(axis.dot(tangent)) : 0) +
                       (abs(y) <= 1e-9 ? half.y*abs(side.dot(tangent)) : 0)
            return (middle-span,middle+span)
        }
        var side: Vec2 { axis.perpendicular }
        func radius(on n:Vec2) -> Double {
            circle ? half.x : half.x*abs(axis.dot(n))+half.y*abs(side.dot(n))
        }
        var wallExtent: Vec2 { Vec2(radius(on:.unitX),radius(on:.unitY)) }
        var center: Vec2
        var velocity: Vec2
        var origin: Vec2
        // Static colliders have no rotational DOF.
        var omega = 0.0
        var angle = 0.0
        var angles = [Double]()
        var x = [Double]()
        var y = [Double]()
    }

    static func candidate(_ l: Layer) -> Bool {
        l.parentID == nil && [.vector,.text,.image].contains(l.kind) &&
        l.boundBoneIDs.isEmpty && l.stageLane == nil && l.pathFollow == nil &&
        l.jointPatch == nil && l.planeTravel == nil && l.planeDistance == nil && l.smartChannels == nil &&
        l.pointAnimation == nil && l.curvers == nil && l.warpCage == nil && l.smartShapes == nil
    }

    private static func requireKeyedTrack(_ track:Track,clock:FrameClock) throws {
        guard !track.isDiscrete,!track.isMuted,track.modifier == nil,
              track.keys.count <= 16_384,
              track.keys.allSatisfy({ key in
                  guard key.time.isFinite,key.time >= 0,key.time <= 86_400,
                        key.value.isFinite,abs(key.value) <= 1e6,key.motion == nil,key.easing == .linear,
                        let frame = Int(exactly:(key.time*clock.rate).rounded()) else { return false }
                  let exact = clock.seconds(frame)
                  return abs(key.time-exact) <= 8*max(key.time.ulp,exact.ulp)
              }),
              zip(track.keys,track.keys.dropFirst()).allSatisfy({ $0.time + 1e-9 < $1.time })
        else { throw Problem.keyedObstacle }
    }

    private static func fits(_ center:Vec2,extent:Vec2,canvas:Vec2,boundary:Boundary) -> Bool {
        center.x.isFinite && center.y.isFinite && abs(center.x) <= 1e6 && abs(center.y) <= 1e6 &&
        (!boundary.hasSides || (center.x >= extent.x-1e-7 &&
            center.x <= canvas.x-extent.x+1e-7 && center.y >= extent.y-1e-7)) &&
        (!boundary.hasFloor || center.y <= canvas.y-extent.y+1e-7)
    }

    private static func item(_ b: Body, in p: Project, start: Double, boundary: Boundary) throws -> Item {
        guard let i = p.layerIndex(b.id), candidate(p.layers[i]) else { throw Problem.layer }
        let l = p.layers[i], a = l.anim
        guard !p.linkedSceneList.contains(where: { $0.layers.values.contains(b.id) }),
              !p.smartBoneList.contains(where: { $0.enabled && $0.targets.contains(where: { $0.targetID == b.id }) }),
              !p.actionInstanceList.contains(where: { instance in
                  p.actionList.contains { $0.id == instance.clipID && $0.layers[b.id] != nil }
              }) else { throw PhysicsKeys.Problem.driven }
        if b.followsKeys {
            guard l.visible,l.timelineBlock == nil,l.holdLocalShutter != true,l.sourceSample == nil,
                  l.rigDriverIDs.isEmpty,l.childIDs.isEmpty,a.opacity.isEmpty,l.maskStencils.isEmpty,
                  !p.layers.contains(where:{ $0.maskStencils.contains(where:{ $0.source == l.id }) })
            else { throw Problem.keyedObstacle }
            try requireKeyedTrack(a.x,clock:p.frameClock)
            try requireKeyedTrack(a.y,clock:p.frameClock)
        } else {
            for track in [a.x,a.y] { try PhysicsKeys.writable(track,at:start) }
        }
        for track in [a.rotation,a.scaleX,a.scaleY] { try PhysicsKeys.writable(track,at:start) }
        let sx = a.scaleX.isEmpty ? 1 : a.scaleX.value(at:start)
        let sy = a.scaleY.isEmpty ? 1 : a.scaleY.value(at:start)
        let angle = a.rotation.value(at:start) * Angle.deg2rad
        let dx = a.x.isEmpty ? 0 : a.x.value(at:start)
        let dy = a.y.isEmpty ? 0 : a.y.value(at:start)
        let rest = l.bounds.center - l.pivot
        let origin = l.pivot + Vec2(rest.x*sx,rest.y*sy).rotated(by:angle)
        let center = origin + Vec2(dx,dy)
        let w = abs(sx)*l.bounds.width, h = abs(sy)*l.bounds.height
        let c = abs(cos(angle)), s = abs(sin(angle))
        var half = Vec2(w*c + h*s,w*s + h*c) / 2
        if b.proxy == .circle { let r = max(half.x,half.y); half = Vec2(r,r) }
        let oriented = b.proxy == .orientedBox || b.proxy == .rotatingBox
        let axis = oriented ? Vec2.unitX.rotated(by:angle) : .unitX
        if oriented { half = Vec2(w,h)/2 }
        let item = Item(index:i,circle:b.proxy == .circle,invMass:b.mass == 0 ? 0 : 1/b.mass,
                        half:half,axis:axis,rotatingBox:b.proxy == .rotatingBox,
                        center:center,velocity:b.velocity,origin:origin,
                        omega:b.spin*Angle.deg2rad,angle:angle)
        let extent = item.wallExtent
        guard w.isFinite,h.isFinite,half.x.isFinite,half.y.isFinite,w > 0,h > 0,half.x >= 2,half.y >= 2,
              abs(dx) <= 1e6, abs(dy) <= 1e6,
              fits(center,extent:extent,canvas:Vec2(p.canvasWidth,p.canvasHeight),boundary:boundary)
        else { throw Problem.extent }
        return item
    }

    /// Normal points from a towards b. Evaluate disk/box in the box
    /// basis, and box/box with all four separating axes. No AABB-only
    /// false contacts on tilted platforms or thin rotated obstacles.
    private static func contact(_ a: Item,_ b: Item) -> (Vec2,Double)? {
        let d = b.center-a.center
        let ea = a.wallExtent, eb = b.wallExtent
        guard abs(d.x) <= ea.x+eb.x, abs(d.y) <= ea.y+eb.y else { return nil }
        if a.circle && b.circle {
            let length = d.length, overlap = a.half.x+b.half.x-length
            return overlap < 0 ? nil : (length < 1e-10 ? .unitX : d/length,overlap)
        }
        if a.circle != b.circle {
            let disk = a.circle ? a : b, box = a.circle ? b : a
            let offset = disk.center-box.center
            let x = offset.dot(box.axis), y = offset.dot(box.side)
            let qx = min(box.half.x,max(-box.half.x,x))
            let qy = min(box.half.y,max(-box.half.y,y))
            let toward = box.axis*(qx-x)+box.side*(qy-y)
            let distance = toward.length, r = disk.half.x
            guard distance <= r else { return nil }
            let n:Vec2, depth:Double
            if distance > 1e-10 {
                n = toward/distance; depth = r-distance
            } else {
                let dx = box.half.x-abs(x), dy = box.half.y-abs(y)
                // Disk center is inside/on the rectangle. The impulse
                // pushes the disk out through the nearest face.
                if dx < dy {
                    n = box.axis*(x < 0 ? 1 : -1); depth = r+max(0,dx)
                } else {
                    n = box.side*(y < 0 ? 1 : -1); depth = r+max(0,dy)
                }
            }
            return (a.circle ? n : -n,depth)
        }
        var best = Double.infinity, normal = Vec2.unitY
        // Y before X preserves the old axis-aligned tie rule.
        for axis in [a.side,a.axis,b.side,b.axis] {
            let projection = d.dot(axis)
            let depth = a.radius(on:axis)+b.radius(on:axis)-abs(projection)
            guard depth >= 0 else { return nil }
            if depth < best {
                best = depth; normal = axis*(projection < 0 ? -1 : 1)
            }
        }
        return (normal,best)
    }

    /// Two-point normal impulse complementarity solve. The effective
    /// mass matrix is symmetric; allow either endpoint to lift off rather
    /// than pulling the bodies together with a negative normal impulse.
    /// Returns nil for a degenerate matrix (use the single-contact path).
    static func pairedNormalImpulses(k00:Double,k01:Double,k11:Double,
                                     rhs0:Double,rhs1:Double) -> (Double,Double)? {
        let determinant = k00*k11-k01*k01
        guard k00 > 0, k11 > 0, determinant > 1e-10*k00*k11 else { return nil }
        let a = (k11*rhs0-k01*rhs1)/determinant
        let b = (k00*rhs1-k01*rhs0)/determinant
        if a >= 0 && b >= 0 { return (a,b) }
        let one = max(0,rhs0/k00), two = max(0,rhs1/k11)
        // Check inactive contact residual: its post-impulse closing
        // velocity must not exceed the requested restitution target.
        if rhs1 <= k01*one && rhs0 >= 0 { return (one,0) }
        if rhs0 <= k01*two && rhs1 >= 0 { return (0,two) }
        if rhs0 <= 0 && rhs1 <= 0 { return (0,0) }
        return nil
    }

    private struct ContactImpulse {
        let impact: Bool
        let normal: Double
        let friction: Double
        static let zero = Self(impact:false,normal:0,friction:0)
    }

    /// On a parallel face/face overlap solve both endpoints simultaneously.
    /// Corners, circles and nonparallel support faces retain one contact.
    /// This is a local two-point manifold, not a persistent polygon solver.
    private static func angularResolve(_ a:inout Item,_ b:inout Item,_ normal:Vec2,
                                       _ overlap:Double,_ settings:Settings,wall:Bool) -> ContactImpulse {
        let inverse = a.invMass+b.invMass
        let tangent = normal.perpendicular
        let left = a.support(normal,tangent)
        let right = wall ? left : b.support(-normal,tangent)
        let low = max(left.0,right.0), high = min(left.1,right.1)
        let coordinate = (low+high)/2
        let ia = a.invInertia, ib = b.invInertia
        func cross(_ v:Vec2,_ w:Vec2) -> Double { v.x*w.y-v.y*w.x }
        func arm(_ item:Item,_ n:Vec2,_ coordinate:Double) -> Vec2 {
            n*item.radius(on:n) + tangent*(item.circle ? 0 : coordinate-item.center.dot(tangent))
        }
        let shift = normal*(overlap/inverse)
        a.center -= shift*a.invMass
        b.center += shift*b.invMass
        // Position correction is normal only, so the tangent coordinates
        // of the support endpoints are unchanged by projection.
        func closing(_ ra:Vec2,_ rb:Vec2) -> Double {
            -(b.velocity+rb.perpendicular*b.omega-a.velocity-ra.perpendicular*a.omega).dot(normal)
        }
        func target(_ speed:Double) -> Double {
            (1+(speed > 6 ? settings.restitution : 0))*speed
        }
        var ra = arm(a,normal,coordinate)
        var rb = wall ? .zero : arm(b,-normal,coordinate)
        var impulse:Double
        var impact = false
        var pair:(Double,Double)?
        if !a.circle && !b.circle && high-low > 1e-6 {
            let a0 = arm(a,normal,low), a1 = arm(a,normal,high)
            let b0 = wall ? Vec2.zero : arm(b,-normal,low)
            let b1 = wall ? Vec2.zero : arm(b,-normal,high)
            let an0 = cross(a0,normal), an1 = cross(a1,normal)
            let bn0 = cross(b0,normal), bn1 = cross(b1,normal)
            let s0 = closing(a0,b0), s1 = closing(a1,b1)
            pair = pairedNormalImpulses(k00:inverse+ia*an0*an0+ib*bn0*bn0,
                k01:inverse+ia*an0*an1+ib*bn0*bn1,
                k11:inverse+ia*an1*an1+ib*bn1*bn1,rhs0:target(s0),rhs1:target(s1))
            if let (j0,j1) = pair {
                // A single equivalent normal impulse at the centre of
                // pressure preserves the sum of both endpoint torques.
                let total = j0+j1
                guard total > 0 else { return .zero }
                let pressure = low+(high-low)*(j1/total)
                ra = arm(a,normal,pressure)
                rb = wall ? .zero : arm(b,-normal,pressure)
                impact = (j0 > 0 && s0 > 6) || (j1 > 0 && s1 > 6)
            }
        }
        if let (j0,j1) = pair {
            impulse = j0+j1
        } else {
            let speed = closing(ra,rb)
            guard speed > 0 else { return .zero }
            let an = cross(ra,normal), bn = cross(rb,normal)
            impulse = target(speed)/(inverse+ia*an*an+ib*bn*bn)
            impact = speed > 6
        }
        let change = normal*impulse
        a.velocity -= change*a.invMass; b.velocity += change*b.invMass
        a.omega -= ia*cross(ra,change); b.omega += ib*cross(rb,change)
        // For a shared flat face the normal lever arm determines
        // tangential effective mass, so aggregate Coulomb friction at
        // the same centre of pressure without duplicating friction.
        let slip = (b.velocity+rb.perpendicular*b.omega-a.velocity-ra.perpendicular*a.omega).dot(tangent)
        let at = cross(ra,tangent), bt = cross(rb,tangent)
        let limit = settings.friction*impulse
        let slide = min(limit,max(-limit,-slip/(inverse+ia*at*at+ib*bt*bt)))
        let friction = tangent*slide
        a.velocity -= friction*a.invMass; b.velocity += friction*b.invMass
        a.omega -= ia*cross(ra,friction); b.omega += ib*cross(rb,friction)
        return ContactImpulse(impact:impact,normal:impulse,friction:abs(slide))
    }

    private struct ContactCoupling {
        var normal = 0.0
        var tangent = 0.0
        var cross = 0.0
    }

    /// Sequential impulses and position projection. Static surfaces use zero
    /// inverse mass. Suppress micro-bounces under gravity at resting contacts.
    private static func resolve(_ a: inout Item, _ b: inout Item, _ normal: Vec2, _ overlap: Double, _ settings: Settings, wall:Bool = false, coupled: ContactCoupling = ContactCoupling()) -> ContactImpulse {
        if (a.rotatingBox && a.angular) || (b.rotatingBox && b.angular) {
            return angularResolve(&a,&b,normal,overlap,settings,wall:wall)
        }
        let inverse = a.invMass + b.invMass
        let shift = normal*(overlap/inverse)
        a.center -= shift*a.invMass
        b.center += shift*b.invMass
        let relative = b.velocity-a.velocity, speed = -relative.dot(normal)
        guard speed > 0 else { return .zero }
        // A central impact on a linked body can accelerate its partner
        // too. Solve using the inverse mass after projection. A nearly
        // singular contact is left to substep iteration / refusal.
        let effective = inverse-coupled.normal
        let impulse = (1 + (speed > 6 ? settings.restitution : 0))*speed /
            (effective > 1e-8*inverse ? effective : inverse)
        let limit = impulse*settings.friction, tangent = normal.perpendicular
        // Both contact points have opposite lever arms, hence identical
        // torque signs after applying the pair of opposing tangential impulses.
        let ia = settings.rolling && a.circle ? 2*a.invMass : 0
        let ib = settings.rolling && b.circle ? 2*b.invMass : 0
        // A tilted link couples normal momentum into tangential slip.
        let slip = relative.dot(tangent) - a.omega*a.half.x - b.omega*b.half.x - coupled.cross*impulse
        let tangentMass = max(1e-8*inverse,inverse + ia + ib - coupled.tangent)
        let slide = min(limit,max(-limit,-slip/tangentMass))
        a.omega -= slide*ia/a.half.x
        b.omega -= slide*ib/b.half.x
        let change = normal*impulse + tangent*slide
        a.velocity -= change*a.invMass
        b.velocity += change*b.invMass
        return ContactImpulse(impact:speed > 6,normal:impulse,friction:abs(slide))
    }

    /// One centre-to-centre distance constraint. A rod transmits tension and
    /// compression; a slack rope transmits neither. No moment at either centre.
    private struct Joint {
        let i: Int
        let j: Int
        let mode: Link
        let length: Double
        let shareA: Double
        let shareB: Double

        init(_ settings: Settings, items: [Item], project: Project) throws {
            guard settings.bodies.count >= 2,
                  let first = items.firstIndex(where:{ project.layers[$0.index].id == settings.bodies[0].id }),
                  let second = items.firstIndex(where:{ project.layers[$0.index].id == settings.bodies[1].id })
            else { throw Problem.settings }
            let a = items[first], b = items[second]
            let span = a.center.distance(to:b.center)
            let sum = a.invMass+b.invMass
            guard first != second, sum > 0, span.isFinite, span > 1e-6 else { throw Problem.settings }
            i = first; j = second; mode = settings.link; length = span
            shareA = a.invMass/sum; shareB = b.invMass/sum
        }

        /// Schur complement of the distance row in a normal impact on
        /// ONE endpoint. The other collider may be a third body or a wall.
        /// An inward hit on a taut rope merely releases it. Coupling in
        /// frictional and angular contacts remains iterative.
        func reduction(_ items: [Item], a: Int, b: Int?, normal: Vec2) -> ContactCoupling {
            let first = a == i || a == j
            let second = b == i || b == j
            guard first != second else { return ContactCoupling() }
            let end = first ? a : (b ?? a)
            let other = end == i ? j : i
            let delta = items[end].center-items[other].center
            let span = delta.length
            guard span > 1e-8 else { return ContactCoupling() }
            let dot = (delta/span).dot(first ? -normal : normal)
            if mode == .rope && (span < length-1e-8 || dot <= 0) { return ContactCoupling() }
            let w = items[end].invMass
            let tangent = normal.perpendicular
            let along = (delta/span).dot(first ? -tangent : tangent)
            let rate = w*(end == i ? shareA : shareB)
            return ContactCoupling(normal:rate*dot*dot,tangent:rate*along*along,cross:rate*dot*along)
        }

        /// RATTLE drift correction along the OLD normal before the final
        /// velocity projection. Simple radial renormalization would bleed
        /// tangential speed even on a free circular orbit. Keep the nearby
        /// root only; the adaptive step must resolve any larger turn.
        func drift(_ items: inout [Item], from old: Vec2, dt: Double) throws {
            let d = items[j].center-items[i].center
            if mode == .rope && (old.length < length-1e-8 || d.length <= length) { return }
            let normal = old.normalized
            let along = d.dot(normal), across = d.dot(normal.perpendicular)
            guard along > 0, abs(across) < length else { throw PhysicsKeys.Problem.unstable }
            let error = along-sqrt(max(0,(length-across)*(length+across)))
            let correction = normal*error
            items[i].center += correction*shareA
            items[j].center -= correction*shareB
            items[i].velocity += correction*(shareA/dt)
            items[j].velocity -= correction*(shareB/dt)
        }

        /// Project again after contact impulses so obstacles and walls
        /// influence BOTH bodies. Rope engagement consumes outward relative
        /// velocity only. Return a residual in pixels for the iteration cap.
        func project(_ items: inout [Item], dt: Double) throws -> Double {
            let d = items[j].center-items[i].center
            let span = d.length
            guard span.isFinite, span > 1e-8 else { throw PhysicsKeys.Problem.unstable }
            if mode == .rope && span < length-1e-8 { return 0 }
            let normal = d/span
            let gap = mode == .rope ? max(0,span-length) : span-length
            let radial = (items[j].velocity-items[i].velocity).dot(normal)
            let speed = mode == .rope ? max(0,radial) : radial
            guard speed.isFinite else { throw PhysicsKeys.Problem.unstable }
            items[i].center += normal*(gap*shareA)
            items[j].center -= normal*(gap*shareB)
            items[i].velocity += normal*(speed*shareA)
            items[j].velocity -= normal*(speed*shareB)
            return max(abs(gap),abs(speed)*dt)
        }
    }

    /// Conservative swept overlap of immutable envelopes within one linear
    /// output interval. Mere touching is legal. Using an enclosing box for
    /// circles / fixed-angle boxes can refuse a corner graze; never relocate
    /// prescribed art or run the impulse solve with two zero inverse masses.
    private static func prescribedIntersects(_ from:Vec2,_ to:Vec2,extent:Vec2,
                                             fixed:Item) -> Bool {
        var lo = 0.0,hi = 1.0
        let change = to-from, start = from-fixed.center, bound = extent+fixed.wallExtent
        for (u,du,b) in [(start.x,change.x,bound.x),(start.y,change.y,bound.y)] {
            let inner = b-1e-7
            if abs(du) <= 1e-12 {
                if abs(u) >= inner { return false }
                continue
            }
            let a = (-inner-u)/du,c = (inner-u)/du
            lo = max(lo,min(a,c)); hi = min(hi,max(a,c))
            if lo >= hi { return false }
        }
        return lo < hi
    }

    private struct Prescribed {
        let index:Int
        let centers:[Vec2]
        let velocities:[Vec2]
    }

    private static func prescribed(_ settings:Settings,items:[Item],frames:ClosedRange<Int>,in p:Project) throws -> Prescribed? {
        guard let body = settings.bodies.first(where:\.followsKeys) else { return nil }
        let selected = Set(settings.bodies.map(\.id))
        guard let index = items.firstIndex(where:{ p.layers[$0.index].id == body.id }),
              !p.localLayerReferences.contains(where:{ selected.contains($0.key) || selected.contains($0.value.source) })
        else { throw Problem.keyedObstacle }
        let layer = p.layers[items[index].index], x = layer.anim.x, y = layer.anim.y
        let start = items[index].origin, extent = items[index].wallExtent
        let canvas = Vec2(p.canvasWidth,p.canvasHeight),clock = p.frameClock,interval = clock.seconds(1)
        let fixed = items.indices.filter { $0 != index && items[$0].invMass == 0 }
        var centers = [Vec2](),velocities = [Vec2]()
        for frame in frames {
            let t = clock.seconds(frame)
            let offset = Vec2(x.isEmpty ? 0 : x.value(at:t),y.isEmpty ? 0 : y.value(at:t))
            let center = start+offset
            guard abs(offset.x) <= 1e6,abs(offset.y) <= 1e6,
                  fits(center,extent:extent,canvas:canvas,boundary:settings.boundary)
            else { throw Problem.extent }
            if let previous = centers.last {
                let velocity = (center-previous)/interval
                guard abs(velocity.x) <= 4096+1e-8,abs(velocity.y) <= 4096+1e-8 else { throw Problem.keyedObstacle }
                guard !fixed.contains(where:{ prescribedIntersects(previous,center,extent:extent,fixed:items[$0]) })
                else { throw Problem.prescribedOverlap }
                velocities.append(velocity)
            }
            centers.append(center)
        }
        guard velocities.contains(where:{ $0.length > 1e-7 }) else { throw Problem.keyedObstacle }
        return Prescribed(index:index,centers:centers,velocities:velocities)
    }

    @discardableResult
    static func bake(_ settings: Settings, in p: inout Project) throws -> Report {
        guard settings.valid, (4...65_536).contains(p.canvasWidth), (4...65_536).contains(p.canvasHeight)
        else { throw Problem.settings }
        let frames = try PhysicsKeys.window(settings.first,settings.last,in:p)
        let clock = p.frameClock, start = clock.seconds(settings.first)
        // Document order, never dictionary iteration or selection order.
        var items = try settings.bodies.map { try item($0,in:p,start:start,boundary:settings.boundary) }.sorted { $0.index < $1.index }
        let moving = items.indices.filter { items[$0].invMass > 0 }
        let keyed = try prescribed(settings,items:items,frames:frames,in:p)
        if settings.rolling {
            guard moving.contains(where:{ items[$0].circle || items[$0].rotatingBox }) else { throw Problem.settings }
            for i in moving where items[i].circle || items[i].rotatingBox {
                let l = p.layers[items[i].index]
                guard l.bounds.center.distance(to:l.pivot) <= 1e-6 else { throw Problem.layer }
                if items[i].rotatingBox && settings.boundary == .closed {
                    // Every possible orientation must fit within the closed stage.
                    guard items[i].half.length*2 <= min(p.canvasWidth,p.canvasHeight) else { throw Problem.extent }
                }
                items[i].angular = true
            }
        }
        var pairs = [(Int,Int)]()
        for i in items.indices {
            for j in items.indices where j > i && (items[i].invMass > 0 || items[j].invMass > 0) {
                if let (_,depth) = contact(items[i],items[j]), depth > 1e-7 { throw Problem.overlap }
                pairs.append((i,j))
            }
        }
        let joint: Joint?
        if settings.link == .free { joint = nil }
        else { joint = try Joint(settings,items:items,project:p) }
        if let joint { _ = try joint.project(&items,dt:0) }
        let canvas = Vec2(p.canvasWidth,p.canvasHeight)
        let maxTravel = 0.35 * (items.map { min($0.half.x,$0.half.y) }.min() ?? 2)
        let acceleration = Vec2(settings.wind,settings.gravity)
        var impacts = 0, firstImpact: Int?, steps = 0
        var peakNormal: ContactLoad?, peakFriction: ContactLoad?
        let frameInterval = clock.seconds(1)
        for f in frames {
            var normalTotals = Array(repeating:0.0,count:items.count)
            var frictionTotals = Array(repeating:0.0,count:items.count)
            let segment = f-settings.first-1
            var remaining = segment < 0 ? 0 : frameInterval
            if let keyed,segment >= 0 {
                let i = keyed.index,newVelocity = keyed.velocities[segment]
                let priorVelocity = items[i].velocity
                items[i].center = keyed.centers[segment]
                items[i].velocity = newVelocity
                // A key can change velocity discontinuously while two
                // proxies are already touching. Resolve the NEW velocity
                // before drifting, once per changed segment, never as a
                // duplicate bounce using the outgoing segment's velocity.
                if (newVelocity-priorVelocity).length > 1e-7 {
                    for (a,b) in pairs where a == i || b == i {
                        guard let (normal,depth) = contact(items[a],items[b]) else { continue }
                        var right = items[b]
                        let impulse = resolve(&items[a],&right,normal,depth,settings)
                        items[b] = right
                        if impulse.impact { impacts += 1; if firstImpact == nil { firstImpact = f } }
                        normalTotals[a] += impulse.normal; normalTotals[b] += impulse.normal
                        frictionTotals[a] += impulse.friction; frictionTotals[b] += impulse.friction
                    }
                }
            }
            while remaining > 1e-12 {
                steps += 1
                guard steps <= 30_000, steps*(pairs.count+moving.count) <= 350_000, !Task.isCancelled else {
                    throw PhysicsKeys.Problem.unstable
                }
                // Re-evaluate speed after every impact. Even two approaching
                // bodies move under one minimum half-extent per substep.
                let prescribedSpeed = keyed.map { items[$0.index].velocity.length } ?? 0
                let speed = moving.reduce(prescribedSpeed) { peak,i in
                    let item = items[i]
                    return max(peak,item.velocity.length+(item.rotatingBox && item.angular ? abs(item.omega)*item.half.length : 0))
                }
                let dt = min(remaining,1.0/120.0,maxTravel/max(1,speed+acceleration.length/120))
                guard dt > 1e-12, speed < 1e6 else { throw PhysicsKeys.Problem.unstable }
                remaining -= dt
                let axis = joint.map { items[$0.j].center-items[$0.i].center } ?? .zero
                for i in moving {
                    let v = items[i].velocity
                    items[i].center += (v + acceleration*(0.5*dt))*dt
                    items[i].velocity += acceleration*dt
                    items[i].angle += items[i].omega*dt
                    if items[i].rotatingBox && items[i].angular {
                        items[i].axis = Vec2.unitX.rotated(by:items[i].angle)
                    }
                }
                if let keyed {
                    let next = keyed.centers[segment+1]
                    let fraction = max(0,min(1,remaining/frameInterval))
                    // Absolute interpolation, not accumulated drifts. At
                    // the exact right frame use the original track sample.
                    items[keyed.index].center = remaining <= 1e-12 ? next :
                        next+(keyed.centers[segment]-next)*fraction
                }
                if let joint {
                    try joint.drift(&items,from:axis,dt:dt)
                    _ = try joint.project(&items,dt:dt)
                }
                let iterations = joint == nil ? 16 : 48
                for iteration in 0..<iterations {
                    var penetration = 0.0
                    for (i,j) in pairs {
                        guard let (normal,depth) = contact(items[i],items[j]) else { continue }
                        penetration = max(penetration,depth)
                        var right = items[j]
                        let coupled = joint?.reduction(items,a:i,b:j,normal:normal) ?? ContactCoupling()
                        let impulse = resolve(&items[i],&right,normal,depth,settings,coupled:coupled)
                        if impulse.impact { impacts += 1; if firstImpact == nil { firstImpact = f } }
                        normalTotals[i] += impulse.normal; normalTotals[j] += impulse.normal
                        frictionTotals[i] += impulse.friction; frictionTotals[j] += impulse.friction
                        items[j] = right
                        if let joint, impulse.normal > 0 {
                            penetration = max(penetration,try joint.project(&items,dt:dt))
                        }
                    }
                    for i in moving where settings.boundary.hasFloor {
                        let extent = items[i].wallExtent
                        let minPos = extent, maxPos = canvas - extent
                        let c = items[i].center
                        var faces = [(Vec2,Double)]()
                        if settings.boundary.hasSides {
                            faces = [(Vec2(-1,0),minPos.x-c.x),(Vec2(1,0),c.x-maxPos.x),
                                     (Vec2(0,-1),minPos.y-c.y)]
                        }
                        faces.append((Vec2(0,1),c.y-maxPos.y))
                        for (normal,depth) in faces where depth >= 0 {
                            penetration = max(penetration,depth)
                            var wall = items[i]; wall.invMass = 0; wall.velocity = .zero; wall.omega = 0; wall.angular = false
                            let coupled = joint?.reduction(items,a:i,b:nil,normal:normal) ?? ContactCoupling()
                            let impulse = resolve(&items[i],&wall,normal,depth,settings,wall:true,coupled:coupled)
                            if impulse.impact { impacts += 1; if firstImpact == nil { firstImpact = f } }
                            normalTotals[i] += impulse.normal
                            frictionTotals[i] += impulse.friction
                        }
                    }
                    if let joint {
                        let residual = try joint.project(&items,dt:dt)
                        penetration = max(penetration,residual)
                    }
                    if penetration < 1e-6 { break }
                    if iteration == iterations-1 && (joint != nil || penetration > 0.025) {
                        throw PhysicsKeys.Problem.unstable
                    }
                }
            }
            for i in moving {
                let normalLoad = normalTotals[i]/frameInterval
                let frictionLoad = frictionTotals[i]/frameInterval
                guard normalLoad.isFinite, frictionLoad.isFinite else { throw PhysicsKeys.Problem.unstable }
                let id = p.layers[items[i].index].id
                if normalLoad > (peakNormal?.value ?? 0) {
                    peakNormal = ContactLoad(layerID:id,frame:f,value:normalLoad)
                }
                if frictionLoad > (peakFriction?.value ?? 0) {
                    peakFriction = ContactLoad(layerID:id,frame:f,value:frictionLoad)
                }
                let offset = items[i].center - items[i].origin
                guard abs(offset.x) <= 1e6, abs(offset.y) <= 1e6 else { throw PhysicsKeys.Problem.unstable }
                if items[i].angular {
                    let degrees = items[i].angle / Angle.deg2rad
                    guard abs(degrees) <= 1e6 else { throw PhysicsKeys.Problem.unstable }
                    items[i].angles.append(degrees)
                }
                items[i].x.append(offset.x); items[i].y.append(offset.y)
            }
        }
        var draft = p, changed = false, rotationKeys = 0
        for i in moving {
            let body = items[i]
            let j = body.index
            if body.x.contains(where:{ abs($0-body.x[0]) > 1e-7 }) || body.y.contains(where:{ abs($0-body.y[0]) > 1e-7 }) {
                changed = true
            }
            if let angle = body.angles.first {
                if body.angles.contains(where:{ abs($0-angle) > 1e-7 }) { changed = true }
                PhysicsKeys.append(body.angles,to:&draft.layers[j].anim.rotation,first:settings.first,clock:clock)
                rotationKeys += body.angles.count
            }
            PhysicsKeys.append(body.x,to:&draft.layers[j].anim.x,first:settings.first,clock:clock)
            PhysicsKeys.append(body.y,to:&draft.layers[j].anim.y,first:settings.first,clock:clock)
        }
        guard changed else { throw PhysicsKeys.Problem.unchanged }
        if let keyed {
            let original = p.layers[items[keyed.index].index]
            guard draft.layer(original.id) == original else { throw PhysicsKeys.Problem.stale }
        }
        try ProjectFile.validate(draft)
        p = draft
        var report = Report(moving:moving.count,frames:frames.count,impacts:impacts,firstImpact:firstImpact,steps:steps,
                      rotationKeys:rotationKeys,peakNormalLoad:peakNormal,peakFrictionLoad:peakFriction)
        if let joint {
            let a = p.layers[items[joint.i].index], b = p.layers[items[joint.j].index]
            let span = String(format:"%.3f",joint.length)
            report.jointSummary = " · \(joint.mode.title) \(a.name) ↔ \(b.name) · 起始中心距 \(span) px（连接冲量不计入接触载荷）"
        }
        if let keyed {
            let layer = p.layers[items[keyed.index].index]
            report.prescribedSummary = " · 随键障碍 \(layer.name)（原 XY 轨未改写）"
        }
        return report
    }
}
