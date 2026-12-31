import Foundation

/// A contour the model began with a curve instead of a move, left open, or
/// packed with a second shape of the same colour ("… Z M … Z"). The first
/// control point of a leading curve is where the shape starts, a fill closes a
/// contour whether or not it says so, and two shapes in one string are two
/// contours: each is written out the way the grammar reads it, and the ink is
/// repeated for every shape. On 2026-12-19 one scene answer in three began 22
/// of its 32 contours with a curve, and an actor was refused for a leg whose
/// two packed contours were dropped, which left its joint far from the one
/// contour that remained.
func contoursAsWritten(_ value: String) -> [String] {
    let words = value.split(separator: " ").map(String.init)
    guard let ink = words.first, words.count >= 3 else { return [value] }
    var body = Array(words.dropFirst())
    if body.count >= 6, body[0] == "C", Int(body[1]) != nil, Int(body[2]) != nil {
        body = ["M", body[1], body[2]] + body
    }
    var shapes: [[String]] = []
    var current: [String] = []
    for word in body {
        if word == "M", !current.isEmpty {
            if current.last != "Z" { current.append("Z") }
            shapes.append(current)
            current = []
        }
        current.append(word)
    }
    if !current.isEmpty {
        if current.last != "Z" { current.append("Z") }
        shapes.append(current)
    }
    return shapes.map { ink + " " + $0.joined(separator: " ") }
}

/// The first of those, where a caller needs one string.
func contourAsWritten(_ value: String) -> String {
    contoursAsWritten(value).first ?? value
}

/// Local cut-outs use stage units, relative to the contact between feet and ground.
/// The third field of every path is an SVG contour, never markup from a provider.
struct DirectorPart: Codable {
    // Assigned after the wire reply has passed direct-path decoding. This
    // is the model's position in pieces, unrelated to skeleton bind order.
    // Old projects without this field keep their recorded wardrobe rules.
    var inkIndex:Int? = nil
    var floorInk:VectorArt? = nil
    var inkMovement:DirectorInk.Movement? = nil
    var inkFace:DirectorDrawing.FaceMap? = nil
    var portrait:DirectorPortrait? = nil
    // Optional clean plate from the same drawing request. Never insert it
    // into the indexed contours used by fingers, eyes or a paired turn.
    var hiddenInk:VectorArt? = nil
    // Separately drawn cels from this exact front-angle response. Stored
    // with the head for checkpoints, not mixed into its bridge contours.
    var frontMouths:[[VectorShape]]? = nil
    let joint:String
    let pivot:Vec2
    let art:VectorArt
    struct Limb: Codable {
        let hinge:Vec2
        let tip:Vec2
        // Optional palm or toe endpoint, beyond the wrist or ankle.
        let end:Vec2?
        init(hinge:Vec2,tip:Vec2,end:Vec2? = nil) {
            self.hinge = hinge; self.tip = tip; self.end = end
        }

        // A bounded, monotone skin transition across the authored hinge.
        // Reject reversed/overfolded bind axes instead of guessing anatomy.
        func valid(from pivot:Vec2,in bounds:Rect) -> Bool {
            let a = hinge-pivot,b = tip-hinge
            guard [hinge.x,hinge.y,tip.x,tip.y].allSatisfy(\.isFinite),
                  bounds.contains(hinge),bounds.contains(tip),
                  a.length >= 8,b.length >= 8,a.normalized.dot(b.normalized)>=0 else { return false }
            guard let end else { return true }
            let c = end-tip
            // Permit a right-angle ankle in the bind pose, but not a
            // backwards terminal segment or overlapping transition gates.
            guard end.x.isFinite,end.y.isFinite,bounds.contains(end),
                  c.length >= 8,b.normalized.dot(c.normalized)>=0 else { return false }
            return distalWeight(at:tip,from:pivot)>=1-1e-9 &&
                distalWeight(at:end,from:pivot)>=1-1e-9 &&
                terminalWeight(at:pivot)<=1e-9 && terminalWeight(at:hinge)<=1e-9 &&
                terminalWeight(at:end)>=1-1e-9
        }
        func distalWeight(at point:Vec2,from pivot:Vec2) -> Double {
            let a = hinge-pivot,b = tip-hinge
            let axis = (a.normalized+b.normalized).normalized
            let radius = max(4,min(a.length,b.length)*0.25)
            let t = max(0,min(1,0.5+(point-hinge).dot(axis)/(2*radius)))
            return t*t*(3-2*t)
        }
        private func terminalWeight(at point:Vec2) -> Double {
            guard let end else { return 0 }
            let a = tip-hinge,b = end-tip
            let axis = (a.normalized+b.normalized).normalized
            let radius = max(2,min(a.length,b.length)*0.25)
            let t = max(0,min(1,0.5+(point-tip).dot(axis)/(2*radius)))
            return t*t*(3-2*t)
        }
        /// Ordered conditional gates: a terminal bone never acquires
        /// weight from the proximal part of the chain independently.
        func weights(at point:Vec2,from pivot:Vec2) -> [Double] {
            let lower = distalWeight(at:point,from:pivot)
            guard end != nil else { return [1-lower,lower] }
            let terminal = terminalWeight(at:point)
            return [1-lower,lower*(1-terminal),lower*terminal]
        }
        var mirrored:Limb {
            Limb(hinge:Vec2(-hinge.x,hinge.y),tip:Vec2(-tip.x,tip.y),
                 end:end.map { Vec2(-$0.x,$0.y) })
        }
    }
    /// One independently painted lock and its own highlights, in head space.
    /// Indices are valid only for the exact drawing that supplied the hint.
    struct HairLock:Codable,Equatable {
        let first:Int
        let count:Int
        let root:Vec2
        let tip:Vec2
        let flex:Int
        var sidePart:Bool? = nil
        func transformed(_ m:AffineTransform) -> Self {
            Self(first:first,count:count,root:m.apply(root),tip:m.apply(tip),flex:flex,sidePart:sidePart)
        }
        func slots(in art:VectorArt) -> Range<Int>? {
            guard (1...5).contains(count),first >= 0,first <= art.shapes.count-count,
                  (1...100).contains(flex),[root.x,root.y,tip.x,tip.y].allSatisfy(\.isFinite) else { return nil }
            let length = (tip-root).length
            let range = first..<(first+count)
            let group = VectorArt(shapes:Array(art.shapes[range]))
            let b = group.bounds, head = art.bounds
            guard length >= 22,b.contains(root),b.contains(tip),root.y <= head.minY+head.height*0.65,
                  b.width*b.height <= head.width*head.height*0.46,
                  DirectorIdentityAnchor.area(group.shapes[0]) >= 12 else { return nil }
            // A broad face plate is not a strand. Keep both end landmarks
            // near the actual length of the painted lock, handles included.
            let axis = (tip-root).normalized,normal = Vec2(-axis.y,axis.x)
            var low = Double.infinity,high = -Double.infinity
            for point in PointEditing.points(in:group) {
                let vector = point.position-root
                let t = vector.dot(axis)/length
                guard abs(vector.dot(normal)) <= length*0.68,t >= -0.38,t <= 1.42 else { return nil }
                low = min(low,t)
                high = max(high,t)
            }
            guard high >= 0.8,low <= 0.2 else { return nil }
            return range
        }
    }
    private(set) var hair:[HairLock]? = nil

    func withHair(_ locks:[HairLock]?) -> Self {
        var copy = self
        copy.hair = nil
        guard joint == "头",let locks,(1...3).contains(locks.count) else { return copy }
        var used = Set<Int>()
        for lock in locks {
            guard let slots = lock.slots(in:art),used.isDisjoint(with:slots) else { return copy }
            used.formUnion(slots)
        }
        guard used.count < art.shapes.count else { return copy }
        copy.hair = locks
        return copy
    }
    /// Explicit eye / brow groups in paint order. Paired eyes stay on the
    /// head during speech. Speaking profiles use the faceInk suffix.
    struct EyeGroup:Codable,Equatable {
        // Fixed eyelid ink and the white precede the mobile paint.
        // The entire iris travels under one artist-drawn aperture.
        static let eyeCounts=1...16
        static let movingCounts=1...9
        let first:Int
        let eye:Int
        let brow:Int
        let pupil:Int
        // Set only when compiling newly issued drawing commands.
        // Older measured rigs retain their original padded control boxes.
        var inkBounds:Bool? = nil

        func range(in art:VectorArt) -> Range<Int>? {
            guard Self.eyeCounts.contains(eye),(1...2).contains(brow),
                  pupil==0 || Self.movingCounts.contains(pupil),
                  pupil < eye,first >= 0,first <= art.shapes.count-eye-brow else { return nil }
            return first..<(first+eye+brow)
        }
        // A tilted brow and lid may have overlapping axis-aligned boxes
        // while remaining well separated at every common x. On subdivided
        // edges the vertical gap is linear, so its minimum occurs at the x
        // of a vertex of either contour. Keep the old conservative value
        // for legacy rigs, degenerate curves and excessive subdivision.
        static func clearance(_ fixed:[VectorShape],_ marks:[VectorShape],boxGap:Double) -> Double {
            guard boxGap<1.5 else { return boxGap }
            let tolerance=0.0125
            var edges=[(a:Vec2,b:Vec2,lid:Bool)]()
            var knots=Set<Double>()
            for (layer,shape) in (fixed+marks).enumerated() {
                guard let pts=try? DirectorInk.measuredLoop(shape,tolerance:tolerance).line,
                      pts.count>=4,edges.count+pts.count<=4096 else { return boxGap }
                for (p,q) in zip(pts,pts.dropFirst()) {
                    edges.append((p.x<q.x ? p : q,p.x<q.x ? q : p,layer<fixed.count))
                    knots.insert(p.x)
                    knots.insert(q.x)
                }
            }
            let xs=knots.sorted(),slots=Dictionary(uniqueKeysWithValues:xs.enumerated().map { ($1,$0) })
            var low=Array(repeating:Double.infinity,count:xs.count)
            var high=Array(repeating:-Double.infinity,count:xs.count)
            var budget=65536
            for edge in edges {
                let a=edge.a,b=edge.b
                guard let start=slots[a.x],let end=slots[b.x] else { return boxGap }
                budget-=end-start+1
                guard budget>=0 else { return boxGap }
                for j in start...end {
                    let height:Double
                    if start==end {
                        height=edge.lid ? min(a.y,b.y) : max(a.y,b.y)
                    } else {
                        height=a.y+(b.y-a.y)*((xs[j]-a.x)/(b.x-a.x))
                    }
                    if edge.lid { low[j]=min(low[j],height) }
                    else { high[j]=max(high[j],height) }
                }
            }
            var gap=Double.infinity
            for i in xs.indices { gap=min(gap,low[i]-high[i]) }
            return gap.isFinite ? max(boxGap,gap-2*tolerance) : boxGap
        }

        func clearance(in art:VectorArt,eye socket:Rect,brow marks:Rect) -> Double {
            let gap=socket.minY-marks.maxY
            guard inkBounds==true,gap<1.5,let slots=range(in:art) else { return gap }
            let shapes=art.shapes[slots]
            return Self.clearance(Array(shapes.prefix(eye-pupil)),Array(shapes.suffix(brow)),boxGap:gap)
        }

        /// A foreshortened or nearly closed eye can have a long, narrow
        /// opening. Measure the white and moving iris in the artist's own
        /// contours before requesting a larger lid. The preliminary pass
        /// also runs before withApertures installs a valid clipping mask.
        static func readableOpening(_ frame:Rect,drawn:[VectorShape],moving:Int,direct:Bool) -> Bool {
            guard frame.width>=3 else { return false }
            if frame.height>=3 { return true }
            guard direct,movingCounts.contains(moving),moving<drawn.count else { return false }
            let white=DirectorInk.paintBox([drawn[drawn.count-moving-1]])
            guard white.height>1,white.width>1,
                  let travel=DirectorDrawing.Speaking.PupilTravel(art:VectorArt(shapes:drawn),
                      count:moving,allowClip:true),travel.radius>0 else { return false }
            return true
        }

        func boxes(in art:VectorArt) -> (eye:Rect,brow:Rect)? {
            guard let range = range(in:art) else { return nil }
            let shapes = art.shapes[range]
            if inkBounds==true {
                // The iris may be partially behind the lid. It does not
                // change the extent of the visible socket or the brow gap.
                let fixed=Array(shapes.prefix(eye-pupil))
                return (DirectorInk.paintBox(fixed),DirectorInk.paintBox(Array(shapes.suffix(brow))))
            }
            return (VectorArt(shapes:Array(shapes.prefix(eye))).bounds,
                    VectorArt(shapes:Array(shapes.suffix(brow))).bounds)
        }
    }
    // A speaking profile contributes a landmark to angle checks, while
    // its actual motion remains owned by the dialogue overlay.
    private(set) var profileEye:EyeGroup? = nil
    func withProfileEye(_ group:EyeGroup?) -> Self {
        var copy = withEyes(nil)
        if let group,let verified = copy.withEyes([group]).eyeGroups?.first { copy.profileEye = verified }
        return copy
    }
    private(set) var eyeGroups:[EyeGroup]? = nil
    func withEyes(_ requested:[EyeGroup]?) -> Self {
        var copy = self
        copy.profileEye = nil
        copy.eyeGroups=examineEyes(requested,strict:false,scale:1).groups
        return copy
    }

    func eyeIssue(_ groups:[EyeGroup]?,scale:Double=1) -> String? {
        examineEyes(groups,strict:true,scale:scale).error
    }

    func eyeFault(_ groups:[EyeGroup],scale:Double) -> (message:String,at:Int?)? {
        let result=examineEyes(groups,strict:true,scale:scale)
        guard let message=result.error else { return nil }
        return (message,result.at)
    }

    /// The same test drives binding and the model's correction notes. Match
    /// lengths to the active drawing window, including for close drawings.
    private func examineEyes(_ requested:[EyeGroup]?,strict:Bool,scale:Double) -> (groups:[EyeGroup]?,error:String?,at:Int?) {
        func value(_ x:Double) -> String { String(format:"%.2f",x*scale) }
        guard joint=="头",let requested,(1...2).contains(requested.count) else {
            return (nil,"眼眉索引需对应实际绘制的可见眼睛。",nil)
        }
        var occupied=Set<Int>(),boxes=[Rect](),groups=[EyeGroup]()
        // Both lid masks are installed after checking the registration of
        // the entire pair. A defect in the second group can therefore leave
        // even a valid first iris temporarily unmasked. Report structure
        // before travel so the artist gets the actual defective address.
        var movementFault:(String,Int)?
        for lock in hair ?? [] {
            guard let range=lock.slots(in:art) else { return (nil,"头发索引越界，请核对路径起点和条数。",nil) }
            occupied.formUnion(range)
        }
        for (i,group) in requested.enumerated() {
            guard let range=group.range(in:art) else {
                return (nil,"第 \(i+1) 组眼眉索引越界。头层共 \(art.shapes.count) 笔，眼 1–16 笔、眉 1–2 笔、移动瞳孔 0–9 笔，眼部总笔数需大于瞳孔笔数。",i)
            }
            guard occupied.isDisjoint(with:range) else {
                return (nil,"第 \(i+1) 组眼眉与前一组或可动发束共用了笔迹。请把各自的路径和索引分开。",i)
            }
            guard let (eye,brow)=group.boxes(in:art),!eye.isEmpty,!brow.isEmpty else {
                return (nil,"第 \(i+1) 组眼眉未形成完整轮廓。",i)
            }
            let drawn=Array(art.shapes[range].prefix(group.eye))
            guard EyeGroup.readableOpening(eye,drawn:drawn,moving:group.pupil,direct:group.inkBounds==true) else {
                let exception=group.inkBounds==true && group.pupil>0 ?
                    "眯起的眼可更低，让眼白开口宽高均超过 \(value(1))，虹膜中心在内，至少露出四成且仍有移动余量。" : ""
                return (nil,"第 \(i+1) 组固定眼形为 \(value(eye.width))×\(value(eye.height))，宽和高通常都应至少 \(value(3))。"+exception,i)
            }
            let distance=group.clearance(in:art,eye:eye,brow:brow)
            guard distance>=0 else {
                return (nil,"第 \(i+1) 组眉毛侵入固定眼形 \(value(-distance))，请拉开眉毛下缘与眼线的垂直距离。",i)
            }
            guard abs(brow.center.x-eye.center.x)<=max(brow.width,eye.width)*0.55 else {
                return (nil,"第 \(i+1) 组眉心和眼心横向相差 \(value(abs(brow.center.x-eye.center.x)))，请让眉毛在对应眼睛上方。",i)
            }
            occupied.formUnion(range)
            boxes.append(eye)
            let ink=VectorArt(shapes:drawn)
            let moving=DirectorDrawing.Speaking.PupilTravel(art:ink,count:group.pupil) != nil
            if strict,!moving,group.pupil>0,movementFault==nil {
                let start=group.first+group.eye-group.pupil
                let aperture=DirectorInk.paintBox([art.shapes[start-1]])
                let iris=DirectorInk.paintBox([art.shapes[start]])
                let dx=value(iris.center.x-aperture.center.x),dy=value(iris.center.y-aperture.center.y)
                let clipped=DirectorDrawing.Speaking.PupilTravel(art:ink,count:group.pupil,allowClip:true) != nil
                let hint=clipped ? "单独试裁可以移动，整组遮罩未能安装。请检查眼白轮廓的重合点与虹膜边缘。" :
                    "眼白紧接在虹膜之前，让虹膜中心落在眼白内部，虹膜至少露出四成，高光靠近虹膜。"
                movementFault=("第 \(i+1) 组瞳孔无法安全移动。眼白 \(value(aperture.width))×\(value(aperture.height))，虹膜 \(value(iris.width))×\(value(iris.height))，相对眼白中心偏移 (\(dx),\(dy))。"+hint,i)
            }
            groups.append(.init(first:group.first,eye:group.eye,brow:group.brow,pupil:moving ? group.pupil : 0,inkBounds:group.inkBounds))
        }
        guard occupied.count<art.shapes.count else {
            return (nil,"眼眉和发束占用了全部路径，请保留独立的脸部底稿。",nil)
        }
        let skull=VectorArt(shapes:art.shapes.indices.filter { !occupied.contains($0) }.map { art.shapes[$0] }).bounds
        guard !skull.isEmpty else { return (nil,"头部底稿缺少面积。",nil) }
        for (i,verified) in groups.enumerated() {
            // An oversized iris that needs masking must not enlarge the
            // socket before the mask has even had a chance to be installed.
            let group=requested[i].inkBounds==true ? requested[i] : verified
            guard let (eye,brow)=group.boxes(in:art) else { return (nil,"眼眉路径索引无效。",i) }
            let box=eye.union(brow)
            guard skull.contains(Vec2(box.minX,box.minY)),skull.contains(Vec2(box.maxX,box.maxY)) else {
                return (nil,"第 \(i+1) 组眼眉超出头部底稿。检查最外侧眼角、眉梢和高光。",i)
            }
            guard eye.width<=skull.width*0.42,eye.height<=skull.height*0.4 else {
                return (nil,"第 \(i+1) 组眼形 \(value(eye.width))×\(value(eye.height)) 超出头部允许范围 \(value(skull.width*0.42))×\(value(skull.height*0.4))。",i)
            }
            guard brow.width<=skull.width*0.55,brow.height<=skull.height*0.22 else {
                return (nil,"第 \(i+1) 组眉毛超出头部允许范围 \(value(skull.width*0.55))×\(value(skull.height*0.22))。",i)
            }
        }
        if boxes.count==2 {
            let a=boxes[0],b=boxes[1]
            guard a.maxX<b.minX || b.maxX<a.minX else {
                return (nil,"两组眼形水平重合 \(value(min(a.maxX,b.maxX)-max(a.minX,b.minX)))。两眼的固定轮廓之间需要真实间隔。",nil)
            }
            guard abs(a.center.y-b.center.y)<=max(a.height,b.height)*0.65,(0.4...2.5).contains(a.height/b.height) else {
                return (nil,"双眼高度分别为 \(value(a.height))、\(value(b.height))，眼心高差 \(value(abs(a.center.y-b.center.y)))。高差不超过较高一眼高度的 65%，高度比在 0.4–2.5 内。",nil)
            }
        }
        if let (message,owner)=movementFault { return (nil,message,owner) }
        return (groups,nil,nil)
    }

    /// Unitless landmarks survive a different canvas origin or camera size.
    var eyeLine:(y:Double,height:Double)? {
        guard let groups = eyeGroups ?? profileEye.map({ [$0] }),
              withEyes(groups).eyeGroups == groups,art.bounds.height > 0 else { return nil }
        let boxes = groups.compactMap { $0.boxes(in:art)?.eye }
        guard boxes.count == groups.count,!boxes.isEmpty else { return nil }
        let n = Double(boxes.count)
        let y = boxes.reduce(0.0) { $0+$1.center.y }/n
        let h = boxes.reduce(0.0) { $0+$1.height }/n
        let line = (y-art.bounds.minY)/art.bounds.height,ratio = h/art.bounds.height
        guard (0...1).contains(line),ratio.isFinite,ratio > 0,ratio <= 1 else { return nil }
        return (line,ratio)
    }
    static func preserveEyes(_ old:[DirectorPart],in parts:[DirectorPart]) throws {
        guard let before = old.first(where:{ $0.joint == "头" })?.eyeGroups else { return }
        guard let after = parts.first(where:{ $0.joint == "头" })?.eyeGroups,
              before.count == after.count,
              before.filter({ $0.pupil > 0 }).count <= after.filter({ $0.pupil > 0 }).count else {
            throw DirectionFailure("返修需保留原有的眼眉分组和可移动瞳孔，请核对 eyeGroups。")
        }
    }
    /// Thumb through little finger. A digit may carry its nail or highlight
    /// in the next contours. Never derive digit identity from paint colour.
    struct Finger:Codable,Equatable {
        let first:Int
        let count:Int
        let base:Vec2
        let tip:Vec2
        var mirrored:Self {
            Self(first:first,count:count,base:Vec2(-base.x,base.y),tip:Vec2(-tip.x,tip.y))
        }
        func slots(in art:VectorArt) -> Range<Int>? {
            guard (1...3).contains(count),first >= 0,first <= art.shapes.count-count,
                  [base.x,base.y,tip.x,tip.y].allSatisfy(\.isFinite) else { return nil }
            let axis = tip-base,length = axis.length
            guard (5...55).contains(length) else { return nil }
            let range = first..<(first+count)
            let body = VectorArt(shapes:[art.shapes[first]])
            guard body.bounds.contains(base),body.bounds.contains(tip),
                  DirectorIdentityAnchor.area(art.shapes[first]) >= 4 else { return nil }
            let along = axis.normalized,normal = Vec2(-along.y,along.x)
            let ink = VectorArt(shapes:Array(art.shapes[range]))
            for point in PointEditing.points(in:ink) {
                let v = point.position-base
                guard (-0.4...1.38).contains(v.dot(along)/length),
                      abs(v.dot(normal)) <= max(3,length*0.5) else { return nil }
            }
            return range
        }
    }
    private(set) var fingers:[Finger]? = nil
    func withFingers(_ digits:[Finger]?) -> Self {
        var copy = self
        copy.fingers = nil
        guard joint == "近臂" || joint == "远臂",let digits,digits.count == 5,
              let limb,let palm = limb.end,limb.valid(from:pivot,in:art.bounds) else { return copy }
        let span = (palm-limb.tip).length
        var used = Set<Int>()
        for (i,digit) in digits.enumerated() {
            guard let slots = digit.slots(in:art),used.isDisjoint(with:slots),
                  (digit.base-palm).length <= min(40,span*1.6),
                  (digit.tip-digit.base).length <= span*2.5,
                  (digit.base-limb.tip).dot((palm-limb.tip).normalized) >= span*0.25,
                  digits.prefix(i).allSatisfy({ ($0.base-digit.base).length >= 1.5 }) else { return copy }
            used.formUnion(slots)
        }
        // All knuckles must meet some actual non-digit artwork, not just
        // fit the box formed by the five fingers themselves.
        let support = VectorArt(shapes:art.shapes.indices.filter { !used.contains($0) }.map { art.shapes[$0] })
        let covered = DirectorDrawing.Retouch.paintCoverage(support,tolerance:0.25)
        guard covered(palm),digits.allSatisfy({ digit in
            let finger = DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[art.shapes[digit.first]]),tolerance:0.25)
            return covered(digit.base) && finger(digit.base) && finger(digit.tip)
        }) else { return copy }
        copy.fingers = digits
        return copy
    }
    static func fingerArms(_ parts:[DirectorPart]) -> Set<String> {
        Set(parts.filter { $0.fingers != nil }.map(\.joint))
    }
    static func preserveFingers(_ required:Set<String>,in parts:[DirectorPart]) throws {
        guard required.isSubset(of:fingerArms(parts)) else {
            throw DirectionFailure("角色返修需要保留原有的五指轮廓和活动标记。")
        }
    }
    let limb:Limb?
    /// A flexible strip has the same geometric skin gates as a limb, but is
    /// never a candidate for hand, foot, contact or reach solvers.
    struct Trail: Codable {
        let chain:Limb
        // Archived flexible rigs carry flex alone. Issued artwork
        // carries explicit local rotation deltas, including their timing.
        let flex:Int?
        let keys:[[Int]]?
        var tag:String { flex.map { "director:trail:flex:"+String($0) } ?? "director:trail:keys" }
        var mirrored:Self {
            let reflected=keys?.map { row in
                Array(row.prefix(2))+row.dropFirst(2).map { 0 &- $0 }
            }
            return Self(chain:chain.mirrored,flex:flex,keys:reflected)
        }

        static var invalid:DirectionFailure {
            .init("trail 只用于单独的衣带或尾层。points 填 2–3 个实际转折和末端的绝对坐标对。keys 按镜号、时间依次填 [镜号,百分比,各段局部转角…]。每个有动作的镜头填 2–12 行且含 0 和 100，角度为 ±90 内的整数。未动的镜头可略过。不填 flex、limb 和 embrace。")
        }
        static func check(_ rows:[[Int]],count:Int,shots:Int) throws {
            guard (2...3).contains(count),(2...192).contains(rows.count) else { throw invalid }
            var shot=0,percent=100,n=0
            for (index,row) in rows.enumerated() {
                guard row.count==count+2,row[0]>0,row[0]<=shots,row[0]>=shot,
                      (0...100).contains(row[1]),row.dropFirst(2).allSatisfy({ (-90...90).contains($0) }) else {
                    throw DirectionFailure("trail.keys 第 \(index+1) 行收到 \(row.count) 项。\(count) 段要求每行恰好 \(count+2) 个整数，镜号从 1 递增，百分比 0…100，局部转角 -90…90。")
                }
                if row[0] != shot {
                    guard percent==100,row[1]==0 else {
                        throw DirectionFailure("trail.keys 第 \(index+1) 行切换镜头，上一镜必须以 100 结束，新镜头从 0 开始。")
                    }
                    shot=row[0]
                    n=0
                } else if row[1]<=percent {
                    throw DirectionFailure("trail.keys 第 \(index+1) 行时间需要大于上一行的 \(percent)。")
                }
                n+=1
                guard n<=12 else { throw invalid }
                percent=row[1]
            }
            guard percent==100 else { throw invalid }
        }
        func inspect(from origin:Vec2,shots:Int) throws {
            if let flex {
                guard keys==nil,(1...100).contains(flex) else { throw Self.invalid }
                return
            }
            guard let keys else { throw Self.invalid }
            try Self.check(keys,count:chain.end==nil ? 2 : 3,shots:shots)
            let a=chain.hinge-origin,b=chain.tip-chain.hinge
            var turns=[Angle.difference(b.angle,a.angle)*Angle.rad2deg]
            if let last=chain.end { turns.append(Angle.difference((last-chain.tip).angle,b.angle)*Angle.rad2deg) }
            // Linear interpolation of consecutive local angles remains
            // in this same interval. Reject a fold, do not clamp the pose.
            for (i,row) in keys.enumerated() {
                for (j,rest) in turns.enumerated() where abs(rest+Double(row[j+3]))>135 {
                    throw DirectionFailure("trail.keys 第 \(i+1) 行第 \(j+2) 段连同原画弯角 \(Int(rest.rounded()))° 超过 ±135°，会使关节反折。请改该段局部转角。")
                }
            }
        }
    }
    let trail:Trail?
    var skinChain:Limb? { limb ?? trail?.chain }

    /// A planted sole belongs to the terminal link even behind the ankle.
    /// A bisector alone assigns the heel to the shin in a side view. Blend
    /// only below the issued ankle, ending in a rigid sole at the ground.
    /// Both the native mesh and point-pose evaluator use this same field.
    func bindingWeights(_ chain:Limb,at point:Vec2) -> [Double] {
        let raw=chain.weights(at:point,from:pivot)
        guard inkIndex != nil,trail==nil,joint=="近腿" || joint=="远腿",
              let toe=chain.end,abs(toe.y)<=2,abs(art.bounds.maxY)<=3,
              toe.y>chain.tip.y,point.y>chain.tip.y,raw.count==3 else { return raw }
        let u=min(1,(point.y-chain.tip.y)/(toe.y-chain.tip.y))
        let sole=u*u*(3-2*u)
        let thigh=raw[0]*(1-sole),shin=raw[1]*(1-sole)
        return [thigh,shin,raw[2]*(1-sole)+sole]
    }
    // Two authored torso contact landmarks, upper then lower.
    let embrace:[Vec2]?
    private init(joint:String, pivot:Vec2, art:VectorArt,limb:Limb? = nil,trail:Trail? = nil,embrace:[Vec2]? = nil) {
        self.joint = joint; self.pivot = pivot; self.art = art; self.limb = limb; self.trail = trail; self.embrace = embrace
    }
    func withArt(_ replacement:VectorArt) -> Self {
        var copy = Self(joint:joint,pivot:pivot,art:replacement,limb:limb,trail:trail,embrace:embrace)
        copy.inkIndex = inkIndex
        copy.floorInk = floorInk
        copy.inkFace = inkFace
        copy.inkMovement = inkMovement
        copy.hiddenInk = hiddenInk
        if joint == "头",art.shapes.map(\.commands) == replacement.shapes.map(\.commands) {
            copy.frontMouths = frontMouths
            copy.portrait = portrait
        }
        if let fingers,art.shapes.count == replacement.shapes.count,
           fingers.allSatisfy({ digit in
               guard let slots = digit.slots(in:art) else { return false }
               return slots.allSatisfy { art.shapes[$0].commands == replacement.shapes[$0].commands }
           }) { copy = copy.withFingers(fingers) }
        guard art.shapes.count == replacement.shapes.count else { return copy }
        let kept = hair?.filter { lock in
            guard let slots = lock.slots(in:art) else { return false }
            return slots.allSatisfy { art.shapes[$0].commands == replacement.shapes[$0].commands }
        }
        copy = copy.withHair(kept)
        if let profileEye,let range = profileEye.range(in:art),
           range.allSatisfy({ art.shapes[$0].commands == replacement.shapes[$0].commands }) {
            return copy.withProfileEye(profileEye)
        }
        if let eyeGroups,eyeGroups.allSatisfy({ group in
            guard let range = group.range(in:art) else { return false }
            return range.allSatisfy { art.shapes[$0].commands == replacement.shapes[$0].commands }
        }) { copy = copy.withEyes(eyeGroups) }
        return copy
    }
    func withLimb(_ limb:Limb) -> Self {
        var part = Self(joint:joint,pivot:pivot,art:art,limb:limb,trail:trail,embrace:embrace).withFingers(fingers)
        part.inkIndex = inkIndex
        part.floorInk = floorInk
        part.inkFace = inkFace
        part.inkMovement = inkMovement
        part.hiddenInk = hiddenInk
        return part
    }
    func withTrail(_ trail:Trail) -> Self {
        var copy = Self(joint:joint,pivot:pivot,art:art,limb:limb,trail:trail,embrace:embrace)
        copy.inkIndex = inkIndex
        copy.floorInk = floorInk
        copy.inkFace = inkFace
        copy.inkMovement = inkMovement
        copy.hiddenInk = hiddenInk
        return copy
    }
    func withEmbrace(_ points:[Vec2]) -> Self {
        var part = Self(joint:joint,pivot:pivot,art:art,limb:limb,trail:trail,embrace:points)
        part.inkIndex = inkIndex
        part.floorInk = floorInk
        part.inkFace = inkFace
        part.inkMovement = inkMovement
        part.hiddenInk = hiddenInk
        return part
    }
    static func validEmbrace(_ points:[Vec2],in bounds:Rect) -> Bool {
        points.count == 2 && points.allSatisfy { $0.x.isFinite && $0.y.isFinite && bounds.contains($0) } &&
            points[1].y-points[0].y>=12
    }
    func lookingLeft() -> Self {
        var reflected = art.transformed(by:.scale(-1,1))
        for i in reflected.shapes.indices {
            if let g = reflected.shapes[i].gradient,let stops = g.stops,!g.isRadial,
               let a = g.start,let b = g.end {
                reflected.shapes[i].gradient = Gradient(stops:stops,start:Vec2(1-a.x,a.y),end:Vec2(1-b.x,b.y))
                reflected.shapes[i].motionShade=art.shapes[i].motionShade
            } else if joint=="头",let fill=DirectorDrawing.mirroredFaceShade(reflected.shapes[i]) {
                reflected.shapes[i].gradient=fill
            }
        }
        var copy = Self(joint:joint, pivot:Vec2(-pivot.x,pivot.y), art:reflected,
             limb:limb?.mirrored,trail:trail?.mirrored,embrace:embrace?.map { Vec2(-$0.x,$0.y) })
            .withHair(hair?.map { $0.transformed(.scale(-1,1)) })
            .withFingers(fingers?.map { $0.mirrored })
        copy.inkIndex = inkIndex
        copy.floorInk = floorInk?.transformed(by:.scale(-1,1))
        copy.inkFace = inkFace
        copy.inkMovement = inkMovement?.reflected()
        copy.hiddenInk = hiddenInk?.transformed(by:.scale(-1,1))
        copy.portrait = portrait
        if portrait?.view == .left { copy.portrait?.view = .right }
        if portrait?.view == .right { copy.portrait?.view = .left }
        copy.frontMouths = frontMouths?.map { VectorArt(shapes:$0).transformed(by:.scale(-1,1)).shapes }
        return profileEye == nil ? copy.withEyes(eyeGroups) : copy.withProfileEye(profileEye)
    }
    init(_ joint:String,_ x:Double,_ y:Double,_ paths:String) {
        self.joint = joint
        limb = nil
        trail = nil
        embrace = nil
        pivot = Vec2(x,y)
        var svg = "<svg>"
        for row in paths.split(separator:"\n") {
            let parts = row.split(separator:" ",maxSplits:1)
            // The drawing grammar has fills only. SVG's implicit width of 1
            // would pad the bounds and disqualify these paths from inking.
            if parts.count == 2 { svg += "<path fill='#\(parts[0])' stroke-width='0' d='\(parts[1])'/>" }
        }
        art = VectorArt(shapes:SVGParser.parse(svg+"</svg>").shapes)
    }
}

private extension KeyedDecodingContainer {
    /// One whole number, wherever the model put a decimal point.
    func whole(_ key: Key) throws -> Int {
        if let int = try? decode(Int.self, forKey: key) { return int }
        let double = try decode(Double.self, forKey: key)
        guard double.isFinite, abs(double) < 100000 else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "not a coordinate")
        }
        return Int(double.rounded())
    }
    /// A list of whole numbers, or nil when the field is absent or is not one.
    func whole(_ key: Key) -> [Int]? {
        if let ints = try? decode([Int].self, forKey: key) { return ints }
        guard let doubles = try? decode([Double].self, forKey: key) else { return nil }
        var ints: [Int] = []
        for double in doubles {
            guard double.isFinite, abs(double) < 100000 else { return nil }
            ints.append(Int(double.rounded()))
        }
        return ints
    }
}

/// A native four-stop fill on one large authored shape. No extra paths
/// or point slots, so lip guides, smart shapes and paired turns stay aligned.
enum DirectorCelPaint {
    static func rgb(_ hex:String) -> [Int]? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.utf8.count == 6,digits.allSatisfy({ $0.isASCII && $0.isHexDigit }),
              let value = Int(digits,radix:16) else { return nil }
        return [(value >> 16) & 255,(value >> 8) & 255,value & 255]
    }
    static func colour(_ channels:[Int]) -> String {
        "#"+channels.map { String(format:"%02X",min(255,max(0,$0))) }.joined()
    }
    static func apply(_ hint:[Int]?,to part:DirectorPart) -> DirectorPart {
        guard let hint,hint.count == 4,part.art.shapes.indices.contains(hint[0]),
              (0...359).contains(hint[1]),(40...85).contains(hint[2]),(8...32).contains(hint[3]) else { return part }
        var art = part.art
        let slot = hint[0],shape = art.shapes[slot]
        guard shape.gradient == nil,shape.paintStyle == nil,shape.opacity == 1,
              let base = rgb(shape.fillHex),let high = base.max(),high >= 38,
              DirectorIdentityAnchor.area(shape) >= art.bounds.width*art.bounds.height*0.12 else { return part }
        let angle = Double(hint[1])*Angle.deg2rad
        let axis = Vec2(cos(angle),sin(angle))*0.5,centre = Vec2(0.5,0.5)
        let edge = Double(hint[2])/100
        let ink = colour(base),shade = colour(base.map { ($0*(100-hint[3])+50)/100 })
        art.shapes[slot].gradient = Gradient(stops:[
            .init(offset:0,hex:ink),.init(offset:edge-0.008,hex:ink),
            .init(offset:edge+0.008,hex:shade),.init(offset:1,hex:shade)
        ],start:centre-axis,end:centre+axis)
        return part.withArt(art)
    }

    /// Only rebase fills we can account for. Preserve the authored
    /// boundary and the RGB difference of its two tones.
    static func match(_ shape:VectorShape,to target:String) -> VectorShape {
        guard let before = rgb(shape.fillHex),let after = rgb(target),before != after,
              shape.paintStyle == nil,shape.styleLinks == nil else { return shape }
        var result = shape
        let ink = colour(after)
        if let gradient = shape.gradient {
            guard let a = gradient.start,let b = gradient.end,!gradient.isRadial,
                  var stops = gradient.stops,stops.count == 4,
                  stops[0].hex == stops[1].hex,stops[2].hex == stops[3].hex,
                  rgb(stops[0].hex) == before,let shadow = rgb(stops[3].hex) else { return shape }
            let dark = colour((0..<3).map { shadow[$0]+after[$0]-before[$0] })
            for i in stops.indices { stops[i].hex = i < 2 ? ink : dark }
            result.gradient = Gradient(stops:stops,start:a,end:b)
        }
        result.fillHex = ink
        return result
    }
}

/// Explicitly authorised solid-fill replacement on a named, separately
/// drawn garment detail. Never infer "main clothes" from shared skin/ink
/// colours, outline shape, paint order or a model description.
enum DirectorWardrobe {
    struct Recolor: Codable, Hashable, Sendable {
        let part:String
        let from:String
        let to:String
    }

    struct Cue: Codable, Hashable, Sendable {
        let actor:String
        let recolor:Recolor
    }

    struct Result {
        let parts:[DirectorPart]
        let angles:[DirectorBoard.ActorAngle:[DirectorPart]]
        let changedShapes:Int
    }

    static let layers:Set<String> = ["披风","外衣","衣领","腰封","裙摆",
                                     "远袖","远袖口","近袖","近袖口","远裤腿","近裤腿"]
    private static let syntax = DirectionFailure("请在正文前单独写明集号、已有角色、独立纯色服饰层和两个色号，例如「第2集换装：林舟｜外衣 #AABBCC → #445566」。")

    private static func rgb(_ written:String) -> String? {
        guard written.hasPrefix("#"),let channels = DirectorCelPaint.rgb(written) else { return nil }
        return DirectorCelPaint.colour(channels)
    }

    /// Recognise only a reserved, user-authored first-line command. A model
    /// reply, inline dialogue, or descriptive wardrobe mention is not a cue.
    static func header(_ text:String) throws -> (index:Int,cue:Cue)? {
        let claim = #"^\s*第[^\s：:]{1,8}集[ \t]*换装[ \t]*[:：]"#
        guard text.range(of:claim,options:.regularExpression) != nil else { return nil }
        let pattern = #"^[ \t]*第([1-9][0-9]?)集[ \t]*换装[ \t]*[:：][ \t]*([\p{L}\p{N}_ ·.-]{1,32})[ \t]*[｜|][ \t]*([\p{L}]{1,6})[ \t]+(#[0-9a-fA-F]{6})[ \t]*→[ \t]*(#[0-9a-fA-F]{6})[ \t]*$"#
        guard let regex = try? NSRegularExpression(pattern:pattern),
              let m = regex.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),
              let n = Range(m.range(at:1),in:text),let episode = Int(text[n]),
              (2...FilmEpisodePlan.episodeLimit).contains(episode),
              let name = Range(m.range(at:2),in:text),let garment = Range(m.range(at:3),in:text),
              let old = Range(m.range(at:4),in:text),let next = Range(m.range(at:5),in:text),
              let from = rgb(String(text[old])),let to = rgb(String(text[next])),from != to
        else { throw syntax }
        let actor = text[name].trimmingCharacters(in:.whitespaces)
        let part = String(text[garment])
        guard !actor.isEmpty,layers.contains(part) else { throw syntax }
        return (episode-1,.init(actor:actor,recolor:.init(part:part,from:from,to:to)))
    }

    private static func certifiedIndex(_ label:String,swatch:String,in sources:[DirectorPart],
                                       view:String) throws -> Int {
        let failed = DirectionFailure("\(view)的「\(label)」不是已单独分层且全部使用所选色号的实色服饰；未修改演员。")
        guard layers.contains(label),DirectorPartLayout.owners[label] != nil,let colour = rgb(swatch),
              let i = sources.firstIndex(where:{ $0.joint == label }),
              sources[i].hiddenInk == nil,sources[i].frontMouths == nil,
              (1...32).contains(sources[i].art.shapes.count) else { throw failed }
        // All contours must assert exactly one unlinked opaque fill. A
        // shared base swatch is not permission to modify a pattern,
        // gradient, hair highlight, hidden underpaint or a mask operand.
        for shape in sources[i].art.shapes {
            guard shape.opacity==1,shape.gradient==nil,shape.paintStyle==nil,shape.styleLinks==nil,
                  shape.ink==nil,shape.strokeHex==nil,shape.strokeWidth.isFinite,shape.strokeWidth>=0,
                  shape.liquidMode == .normal,shape.liquidHollow != true,shape.liquidRounding==nil,
                  shape.liquidRadiusTrack==nil,shape.paintOrderTrack==nil,shape.pointRig==nil,
                  !shape.hasPointLabels,(4...128).contains(shape.commands.count),
                  case .move = shape.commands[0],shape.commands.last == .close,
                  shape.commands.dropFirst().dropLast().allSatisfy({ command in
                      switch command {
                      case .line,.quad,.cubic: return true
                      case .move,.close: return false
                      }
                  }),
                  DirectorCelPaint.rgb(shape.fillHex) == DirectorCelPaint.rgb(colour),
                  PointEditing.points(in:VectorArt(shapes:[shape])).allSatisfy({ VectorPointAnimation.valid($0.position) }),
                  DirectorIdentityAnchor.area(shape)>0.5 else { throw failed }
        }
        return i
    }

    /// Read back every recorded effective palette field without touching art.
    /// Used by an accepted cast bank and by a newly authored alternate view.
    static func requirePalette(_ colors:[String:String],in parts:[DirectorPart]) throws {
        // An actor with no approved wardrobe changes has nothing to certify here.
        guard !colors.isEmpty else { return }
        guard colors.count <= layers.count else { throw syntax }
        try DirectorPartLayout.check(parts)
        for name in colors.keys.sorted() {
            guard let colour = colors[name] else { throw syntax }
            _ = try certifiedIndex(name,swatch:colour,in:parts,view:"存档视角")
        }
    }

    static func apply(_ changes:[Recolor],to parts:[DirectorPart],
                      angles:[DirectorBoard.ActorAngle:[DirectorPart]] = [:]) throws -> Result {
        guard (1...4).contains(changes.count),Set(changes.map { $0.part }).count == changes.count
        else { throw syntax }
        let edits = try changes.map { change -> Recolor in
            guard layers.contains(change.part),let base = rgb(change.from),let colour = rgb(change.to),base != colour
            else { throw syntax }
            return .init(part:change.part,from:base,to:colour)
        }
        var changed = 0
        func repaint(_ sources:[DirectorPart],label:String) throws -> [DirectorPart] {
            try DirectorPartLayout.check(sources)
            var result = sources
            for edit in edits {
                try Task.checkCancellation()
                let i = try certifiedIndex(edit.part,swatch:edit.from,in:sources,view:label)
                var art = sources[i].art
                for index in art.shapes.indices {
                    let original = art.shapes[index]
                    art.shapes[index].fillHex = edit.to
                    // Full shape witness: compare topology/handles and
                    // every other field, not just a layer or shape count.
                    var proof = art.shapes[index]
                    proof.fillHex = original.fillHex
                    guard proof == original else { throw syntax }
                    changed += 1
                }
                result[i] = sources[i].withArt(art)
            }
            return result
        }
        // Work on detached values. A missing or differently painted inherited
        // angle fails the whole edit; never return a partly recolored actor.
        let primary = try repaint(parts,label:"主视角")
        var variants = angles
        for view in angles.keys.sorted(by:{ $0.rawValue < $1.rawValue }) {
            guard let art = angles[view] else { throw syntax }
            variants[view] = try repaint(art,label:view.label)
        }
        return Result(parts:primary,angles:variants,changedShapes:changed)
    }
}

/// Extra paint layers are children of a known anatomical part. Their
/// order in pieces controls occlusion, independently of the bind order.
/// Never accept arbitrary model text as a joint or parent identifier.
enum DirectorPartLayout {
    static let base = ["远腿","远臂","尾","躯干","头","近腿","近臂","衣带","饰物"]
    static let groups:[(owner:String,details:[String])] = [
        ("头",["后发","前发","头饰","耳饰"]),
        ("躯干",["披风","外衣","衣领","腰封","裙摆"]),
        ("远臂",["远袖","远袖口"]),("近臂",["近袖","近袖口"]),
        ("远腿",["远裤腿"]),("近腿",["近裤腿"])
    ]
    static let names = base + groups.flatMap { $0.details }
    // A numeric child ID only names an attachment, never a style or a
    // drawing procedure. User text cannot become a tag or a repair prompt.
    static let limit=24
    static func freeOwner(_ name:String) -> String? {
        guard name.utf8.count<=12 else { return nil }
        let fields=name.split(separator:"+",omittingEmptySubsequences:false)
        guard fields.count==2,let n=Int(fields[1]),(1...limit).contains(n),String(n)==fields[1],
              base.contains(String(fields[0])) else { return nil }
        return String(fields[0])
    }
    struct Ownership {
        private let named = Dictionary(uniqueKeysWithValues:groups.flatMap { group in
            group.details.map { ($0,group.owner) }
        })
        subscript(_ name:String) -> String? { named[name] ?? freeOwner(name) }
    }
    static let owners=Ownership()
    static let guide = groups.map { $0.owner+" → "+$0.details.joined(separator:",") }.joined(separator:" / ")
    static func valid(_ label:String) -> Bool { names.contains(label) || freeOwner(label) != nil }
    static func issue(_ labels:[String]) -> String? {
        guard (4...limit).contains(labels.count) else { return "pieces 共 \(labels.count) 层，需 4–24 层。" }
        var found=Set<String>()
        for (i,name) in labels.enumerated() {
            guard valid(name) else {
                return "第 \(i+1) 层 part 无效。基础层仅用 \(base.joined(separator:"、"))。任意附加层可将所属基础层名、半角 + 和 1–24 的整数连写为 part，不能用物名代替。"
            }
            guard found.insert(name).inserted else {
                return "第 \(i+1) 层 \(name) 重名。将同层内容合画或用不同的父层+编号分层。"
            }
        }
        let anchors=base.filter(found.contains)
        guard found.contains("头"),found.contains("躯干"),anchors.count>=4 else {
            return "当前基础层 \(anchors.joined(separator:"、"))。需要头、躯干和至少两个其他基础层。附加层不算基础层。"
        }
        for label in labels {
            if let owner=owners[label],!found.contains(owner) { return "\(label) 缺少所属基础层 \(owner)，请补齐或改挂到实际绘制的基础层。" }
        }
        return nil
    }
    static func accepts(_ labels:[String]) -> Bool { issue(labels)==nil }

    static func check(_ parts:[DirectorPart]) throws {
        if let error=issue(parts.map(\.joint)) { throw DirectionFailure(error) }
        if parts.contains(where:{ $0.inkIndex != nil }) {
            guard parts.indices.allSatisfy({ parts[$0].inkIndex==$0 }) else {
                throw DirectionFailure("角色分层顺序与绘画指令不符。")
            }
        }
        for detail in parts {
            guard let owner = owners[detail.joint] else { continue }
            guard let parent = parts.first(where:{ $0.joint == owner }),
                  detail.skinChain == nil, detail.embrace == nil, detail.eyeGroups == nil,
                  detail.profileEye == nil,detail.hair == nil,detail.fingers == nil else {
                throw DirectionFailure("\(detail.joint)须复用\(owner)的绑定，请将关节、眼眉和动态标记保留在对应的基础部件上。",
                                       redraw:detail.inkIndex != nil ? .parts([detail.joint]) : nil)
            }
            let a = detail.art.bounds, b = parent.art.bounds
            guard !a.isEmpty, !b.isEmpty, min(a.maxX,b.maxX) > max(a.minX,b.minX),
                  min(a.maxY,b.maxY) > max(a.minY,b.minY) else {
                var message="\(detail.joint)与\(owner)没有重叠，请把图形画在同一角色坐标系中。"
                if !a.isEmpty,!b.isEmpty {
                    func dimensions(_ box:Rect)->String {
                        [box.minX,box.minY,box.maxX,box.maxY].map { String(format:"%.2f",$0) }.joined(separator:",")
                    }
                    message+="原层及所属基础层的左上右下分别为 [\(dimensions(a))] 和 [\(dimensions(b))]。"
                }
                throw DirectionFailure(message,redraw:detail.inkIndex != nil ? .parts([detail.joint]) : nil)
            }
        }
    }
    static func issuedOrder(_ parts:[DirectorPart]) -> Bool {
        parts.contains { $0.inkIndex != nil || freeOwner($0.joint) != nil }
    }

    static func dressed(_ parts:[DirectorPart],rear:Bool) -> [DirectorPart] {
        // The drawing, including each angle, is already in painter order.
        // A name, material or view must never choose depth on the artist's behalf.
        if issuedOrder(parts) { return parts }
        return archivedOrder(parts,rear:rear)
    }

    private static func archivedOrder(_ parts:[DirectorPart],rear:Bool) -> [DirectorPart] {
        let map = Dictionary(uniqueKeysWithValues:parts.map { ($0.joint,$0) })
        var output = [DirectorPart]()
        func add(_ labels:[String]) { output += labels.compactMap { map[$0] } }
        if !rear { add(["披风","后发"]) }
        for part in parts where owners[part.joint] == nil {
            if part.joint == "头",rear { add(["前发"]) }
            output.append(part)
            switch part.joint {
            case "头":
                if !rear { add(["前发","耳饰","头饰"]) }
            case "躯干":
                add(["外衣","裙摆","腰封","衣领"])
            case "近臂": add(["近袖","近袖口"])
            case "远臂": add(["远袖","远袖口"])
            case "近腿": add(["近裤腿"])
            case "远腿": add(["远裤腿"])
            default: break
            }
        }
        if rear { add(["披风","后发","耳饰","头饰"]) }
        // A high collar wraps over the portrait's neck. Move only the
        // garment, and only if its upper edge remains below the chin.
        if let head=map["头"],let face=head.portrait,let collar=map["衣领"],
           collar.art.bounds.minY >= head.pivot.y-0.10*Double(face.size),
           collar.art.bounds.minY < head.pivot.y+0.07*Double(face.size),
           let c=output.firstIndex(where:{ $0.joint=="衣领" }),
           let h=output.firstIndex(where:{ $0.joint=="头" }),c<h {
            output.remove(at:c)
            output.insert(collar,at:h)
        }
        // A dress covers the top of both legs even when the artist put
        // the near leg above the torso. Keep its separate trousers with it.
        if let skirt = output.firstIndex(where:{ $0.joint == "裙摆" }) {
            let legs = Set(["近腿","远腿","近裤腿","远裤腿"])
            let above = output.dropFirst(skirt+1).filter { legs.contains($0.joint) }
            if !above.isEmpty {
                output.removeAll { part in above.contains(where:{ $0.joint == part.joint }) }
                output.insert(contentsOf:above,at:skirt)
            }
        }
        return output
    }

    private struct Strip {
        let start:Double
        var end:Double
        let ink:String
    }

    // Intersect closed colour contours with an axis-aligned scan line.
    // Each opaque interval is used only as geometric evidence, never as
    // replacement artwork for an exposed part of the silhouette.
    private static func intervals(_ rings:[(String,[Vec2])],at x:Double) -> [Strip] {
        var spans = [Strip]()
        for (ink,ring) in rings {
            guard var a = ring.last else { continue }
            var crossings = [Double]()
            for b in ring {
                if (a.x <= x && x < b.x) || (b.x <= x && x < a.x) {
                    crossings.append(a.y+(b.y-a.y)*(x-a.x)/(b.x-a.x))
                }
                a = b
            }
            crossings.sort()
            for j in stride(from:1,to:crossings.count,by:2) {
                spans.append(Strip(start:crossings[j-1],end:crossings[j],ink:ink))
            }
        }
        return spans.sorted { $0.start == $1.start ? $0.end > $1.end : $0.start < $1.start }
    }

    // Complete a missing strip only if the same local material is painted
    // on both sides and opaque foreground clothing actually covers the gap.
    static func underpaint(_ body:DirectorPart,behind covers:[DirectorPart],legacyFill:Bool=false) -> [VectorShape] {
        guard ["躯干","近腿","远腿","近臂","远臂"].contains(body.joint),!covers.isEmpty else { return [] }
        let b = body.art.bounds
        if let hidden = body.hiddenInk,(1...4).contains(hidden.shapes.count) {
            let inks = Set(body.art.shapes.map { $0.fillHex.uppercased() })
            let opaque = covers.flatMap { $0.art.shapes }.filter { $0.opacity >= 0.99 }
            let veiled = DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:opaque),tolerance:0.2)
            let painted = DirectorDrawing.Retouch.paintCoverage(body.art,tolerance:0.5)
            let accepted = hidden.shapes.filter { shape in
                guard inks.contains(shape.fillHex.uppercased()),shape.opacity == 1,
                      shape.strokeHex == nil,shape.gradient == nil else { return false }
                let ring = LiveCloth.polygon(shape)
                guard let last = ring.last,(3...192).contains(ring.count) else { return false }
                var previous = last,attached = false,missing = false
                for point in ring {
                    let distance = previous.distance(to:point)
                    guard distance.isFinite,distance <= 720 else { return false }
                    let n = max(1,Int(ceil(distance/3)))
                    for i in 1...n {
                        let p = previous.lerp(point,Double(i)/Double(n))
                        guard b.contains(p),veiled(p) else { return false }
                        if painted(p) { attached = true } else { missing = true }
                    }
                    previous = point
                }
                let inside = DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[shape]),tolerance:0)
                let box = Rect.bounding(points:ring)
                for x in 0..<12 {
                    for y in 0..<12 {
                        let p = Vec2(box.minX+box.width*(Double(x)+0.5)/12,box.minY+box.height*(Double(y)+0.5)/12)
                        if inside(p) && !veiled(p) { return false }
                    }
                }
                return attached && missing
            }
            if !accepted.isEmpty { return accepted }
        }
        // The archived constructor generated hidden bridges. An
        // authored drawing can use only its explicit underpaint.
        guard legacyFill else { return [] }
        let sideways = b.width > b.height && body.joint != "躯干"
        func turn(_ p:Vec2) -> Vec2 { sideways ? Vec2(p.y,p.x) : p }
        func contours(_ art:VectorArt) -> [(String,[Vec2])] {
            art.shapes.filter { $0.opacity >= 0.99 }.map { ($0.fillHex,LiveCloth.polygon($0).map(turn)) }
        }
        let surface = contours(body.art)
        let masks = covers.flatMap { contours($0.art) }
        guard surface.count >= 2,!masks.isEmpty else { return [] }
        let width = sideways ? b.height : b.width
        let height = sideways ? b.width : b.height
        let left = sideways ? b.minY : b.minX
        let step = width/32
        guard step > 0.1,height > 12 else { return [] }
        func gap(_ x:Double) -> Strip? {
            let spans = intervals(surface,at:x)
            guard var prior = spans.first else { return nil }
            let veil = intervals(masks,at:x)
            for band in spans.dropFirst() {
                let d = band.start-prior.end
                if d >= 2,d <= min(128,height*0.55),prior.ink == band.ink,
                   prior.end-prior.start >= 2,band.end-band.start >= 2,
                   veil.contains(where:{ $0.start <= prior.end && $0.end >= band.start }) {
                    return Strip(start:prior.end-0.6,end:band.start+0.6,ink:prior.ink)
                }
                if band.end > prior.end { prior = band }
            }
            return nil
        }
        var upper = [Vec2](),lower = [Vec2](),fills = [VectorShape]()
        var ink = ""
        func flush() {
            if upper.count >= 3,let start = upper.first,fills.count < 4 {
                let edge = Array(upper.dropFirst())+Array(lower.reversed())
                var path:[PathCommand] = [.move(turn(start))]
                path += edge.map { .line(turn($0)) }
                path.append(.close)
                fills.append(VectorShape(fillHex:ink,commands:path))
            }
            upper.removeAll()
            lower.removeAll()
        }
        for i in 0..<65 {
            let x = left+step*Double(i)/2
            guard let strip = gap(x) else { flush(); continue }
            if let top = upper.last,let bottom = lower.last,
               ink != strip.ink || abs(top.y-strip.start) > 2*step+1 || abs(bottom.y-strip.end) > 2*step+1 { flush() }
            ink = strip.ink
            upper.append(Vec2(x,strip.start))
            lower.append(Vec2(x,strip.end))
        }
        flush()
        return fills
    }

    struct PaintLayer {
        let name:String
        let driver:DirectorPart
        let art:VectorArt
        let repair:Bool
    }

    static func stack(_ parts:[DirectorPart],angle:DirectorBoard.ActorAngle?) -> [PaintLayer] {
        let order = dressed(parts,rear:angle == .back)
        let issued = issuedOrder(parts)
        let map = Dictionary(uniqueKeysWithValues:parts.map { ($0.joint,$0) })
        var layers = [PaintLayer]()
        for (i,part) in order.enumerated() {
            let driver = owners[part.joint].flatMap { map[$0] } ?? part
            let covers = order.dropFirst(i+1).filter { cover in
                if issued { return true }
                let name = cover.joint
                if owners[name] == part.joint { return true }
                if part.joint.hasSuffix("腿") { return ["裙摆","外衣","披风"].contains(name) }
                return name == "披风"
            }
            let patch = underpaint(part,behind:Array(covers),legacyFill:!issued && parts.contains { $0.portrait != nil })
            if !patch.isEmpty {
                let name = "补绘"+(angle?.label ?? "侧面")+part.joint
                layers.append(PaintLayer(name:name,driver:part,art:VectorArt(shapes:patch),repair:true))
            }
            layers.append(PaintLayer(name:part.joint,driver:driver,art:part.art,repair:false))
        }
        return layers
    }

}

/// Small drawing commands for a text model. Each source row becomes exactly
/// one closed editable contour before any indexing, rig fit or view checks.
/// All handles go through the normal integer path and stage bounds checks.
enum DirectorPen {
    // Split the quadratic at peak pressure. Build both edges with cubic
    // Hermite segments. A changing normal keeps the width perpendicular to
    // the pen's travel, and the joined tangents stay continuous at the peak.
    static func ribbon(_ a:Vec2,_ b:Vec2,_ c:Vec2,width:Double,peak t:Double,lift:Double) -> [Vec2] {
        let left=b-a,right=c-b
        let along=left.lerp(right,t)
        let normal=along.length>0.01 ? along.normalized.perpendicular : (c-a).normalized.perpendicular
        let centre=a.lerp(b,t).lerp(b.lerp(c,t),t)
        let radius=width/2
        let arc=2*along
        // Limit the inner edge on a tight bend so it cannot reverse.
        let curvature=(right-left).dot(normal)/max(0.01,2*along.dot(along))
        let bend=max(-0.72,min(0.72,radius*curvature))
        let entry=left.length>0.01 ? left.normalized.perpendicular : normal
        let exit=right.length>0.01 ? right.normalized.perpendicular : normal
        func side(_ sign:Double) -> [Vec2] {
            let at=centre+normal*(sign*radius)
            let tangent=arc*(1-sign*bend)
            let start=a+left*(2*t/3)+entry*(sign*radius*(2.55-lift*0.9)/3)
            let end=c-right*(2*(1-t)/3)+exit*(sign*radius*lift/3)
            return [start,at-tangent*(t/3),at,at+tangent*((1-t)/3),end]
        }
        return [a]+side(1)+[c]+side(-1).reversed()+[a]
    }

    enum Nib {
        case cel, marker, wash
        init(comic:Bool,ink:Bool) { self=comic ? .marker : ink ? .wash : .cel }

        /// Short sleeve hatching needs a clean tapered silhouette at a few
        /// pixels wide. Elevate the quadratic to a cubic, then offset the
        /// two handles about the chord. The two sides share the same
        /// monotone projection, so the tip cannot cross the return stroke.
        func accent(_ x:Int,_ y:Int,_ a:Int,_ b:Int,_ u:Int,_ v:Int,_ width:Int) -> String {
            let p=Vec2(Double(x),Double(y)),q=Vec2(Double(a),Double(b)),r=Vec2(Double(u),Double(v))
            let chord=r-p,span=chord.length
            let control=(q-p).dot(chord)
            guard width<=8,span<=106,span>Double(width)*2,control>0,control<span*span,
                  abs((q-p).dot(chord.normalized.perpendicular))<0.48*span else {
                return stroke(x,y,a,b,u,v,width)
            }
            let tilt:Double,weight:Double
            switch self {
            case .cel: tilt = -0.24; weight=0.95
            case .marker: tilt=0.28; weight=1.25
            case .wash: tilt = -0.70; weight=1.08
            }
            let normal=chord.normalized.perpendicular*(Double(width)*weight*2/3)
            let start=p.lerp(q,2.0/3),end=r.lerp(q,2.0/3)
            let first=normal*(1-tilt),last=normal*(1+tilt)
            func xy(_ a:Vec2) -> String { "\((a.x*100).rounded()/100) \((a.y*100).rounded()/100)" }
            return "\(x) \(y) C \(xy(start+first)) \(xy(end+last)) \(u) \(v) C \(xy(end-last)) \(xy(start-first)) \(x) \(y)"
        }

        // The native pen works at sub-pixel precision before stage projection.
        // All three nibs keep one shape index for deformations and angle cuts.
        func stroke(_ x:Int,_ y:Int,_ a:Int,_ b:Int,_ u:Int,_ v:Int,_ width:Int) -> String {
            let start=Vec2(Double(x),Double(y)),end=Vec2(Double(u),Double(v))
            let ctrl=Vec2(Double(a),Double(b))
            let span=start.distance(to:end)
            let lean=(ctrl-start).dot(end-start)/max(1,span*span)-0.5
            let peak:Double,lift:Double,weight:Double
            switch self {
            case .cel: peak=0.43; lift=0.85; weight=0.95
            case .marker: peak=0.54; lift=1.9; weight=1.25
            case .wash: peak=0.30; lift=0.24; weight=1.08
            }
            var p=DirectorPen.ribbon(start,ctrl,end,width:min(span*0.76,Double(width)*weight),
                                     peak:peak+max(-0.07,min(0.07,lean*0.25)),lift:lift)
            if self == .wash,width>=6,span>Double(width)*5 {
                // The brush splits as it lifts. Subdivide both edges
                // at matching parameters before cutting out the dry centre.
                func split(_ p:[Vec2],_ t:Double) -> (left:[Vec2],right:[Vec2]) {
                    let a=p[0].lerp(p[1],t),b=p[1].lerp(p[2],t),c=p[2].lerp(p[3],t)
                    let d=a.lerp(b,t),e=b.lerp(c,t),q=d.lerp(e,t)
                    return ([p[0],a,d,q],[q,e,c,p[3]])
                }
                let upper=Array(p[3...6]),lower=Array(p[6...9].reversed())
                let start=split(upper,0.32),end=split(lower,0.32)
                let u=start.right,l=end.right
                let high=split(u,0.70).left,low=split(l,0.70).left
                p.replaceSubrange(4...8,with:Array(start.left.dropFirst())+Array(u.dropFirst())+[
                    u[2].lerp(l[2],0.28),u[1].lerp(l[1],0.28),u[0].lerp(l[0],0.28),
                    high[1].lerp(low[1],0.72),high[2].lerp(low[2],0.78),low[3],
                    low[2],low[1],low[0],end.left[2],end.left[1]
                ])
            }
            func number(_ d:Double)->String { String((d*100).rounded()/100) }
            var path="\(x) \(y)"
            for i in 1..<p.count {
                if i%3==1 { path+=" C" }
                path+=" "+number(p[i].x)+" "+number(p[i].y)
            }
            return path
        }
    }

    static let instructions = """
    For character pieces.paths only, five compact native brushes may replace the ENTIRE M...Z path. Each quoted row still makes ONE editable contour. Six hex digits then a command and space-separated numbers, no trailing Z:
    B x0 y0 cx cy x1 y1 width: a double-tapered quadratic. Width at the middle 0.25–24. Keep the control between ends along the stroke.
    P x0 y0 cx cy x1 y1 width [peak lift] pressure stroke with tapered ends. As for B, optionally append BOTH peak position 25–75 percent and lift 0–10. Defaults 50 and 5 when both omitted. Vary pressure to suit the form.
    A x0 y0 x1 y1 above below: join two pointed ends with two cubic edges. On this precise drawing paper either direction works. Horizontal span ≥0.5, heights 0–40 above and below the chord, at least 0.25 in total. Zero makes one edge straight.
    E cx cy rx ry: ellipse at the given center with radii 0.25–80.
    S x0 y0 x1 y1 ...: interpolate a closed smooth plane through 4–12 distinct x y points in order. Do not repeat the first. Use M/L/Q/C paths for corners. Preserve indices for eyes, hair, limbs and cel fills. Mouth poses and hidden paint use the same brush grammar.
    """

    static func expand(_ row:String) throws -> String { try expand(row,canvas:.character,precise:false) }

    static func expand(_ row:String,canvas:DirectorInk,precise:Bool = true,magnification:Double=1) throws -> String {
        let zoom=precise && magnification.isFinite ? min(8,max(1,magnification)) : 1
        let limit=24*zoom
        let wide=canvas == .scenery
        let words=row.split(separator:" ")
        guard words.count>=2,["B","P","A","E","S"].contains(words[1]) else { return row }
        let bad=DirectionFailure("笔触指令无效。B 需要起点、控制点、终点和中段宽度，P 在此基础上可成对追加最粗位置 25–75 和收笔力度 0–10，A 需要左右端点和上下高度，E 需要中心和双半径，S 需要 4 至 12 个不重复的坐标点。也可改用闭合的 M/L/Q/C 路径。")
        guard row.utf8.count<=(precise ? 320 : 192),words[0].utf8.count==6,words[0].allSatisfy({ $0.isASCII && $0.isHexDigit }),
              words.count<=(precise && words[1]=="S" ? 28 : 26) else { throw bad }
        var v=try words.dropFirst(2).map { word -> Double in
            if precise {
                guard let value=DirectorInk.brushNumber(word),
                      (wide ? -300.0...2220.0 : -999.0...999.0).contains(value) else { throw bad }
                return value
            }
            guard let value=Int(word),(wide ? -300...2220 : -999...999).contains(value) else { throw bad }
            return Double(value)
        }
        var result=String(words[0])
        func emit(_ verb:String,_ points:Vec2...) throws {
            result += " "+verb
            for p in points {
                if precise {
                    guard p.x.isFinite,p.y.isFinite,abs(p.x)<10000,abs(p.y)<10000 else { throw bad }
                    result += " \(DirectorInk.coordinate(p.x)) \(DirectorInk.coordinate(p.y))"
                    continue
                }
                let x=p.x.rounded(),y=p.y.rounded()
                guard (wide ? -300...2220 : -240...240).contains(x),(wide ? -300...1380 : -999...999).contains(y) else { throw bad }
                result += " \(Int(x)) \(Int(y))"
            }
        }
        switch words[1] {
        case "P":
            if precise,v.count==7 { v += [50,5] }
            guard v.count==9,((precise ? 0.25 : 1.0)...limit).contains(v[6]),(25...75).contains(v[7]),(0...10).contains(v[8]) else { throw bad }
            let a=Vec2(v[0],v[1]),b=Vec2(v[2],v[3]),c=Vec2(v[4],v[5])
            guard a.distance(to:c)>=max(4,v[6]*1.5),(b-a).dot(c-a)>0,(c-b).dot(c-a)>0 else { throw bad }
            let p=ribbon(a,b,c,width:v[6],peak:v[7]/100,lift:0.2+v[8]*0.18)
            try emit("M",p[0])
            for i in stride(from:1,to:p.count,by:3) { try emit("C",p[i],p[i+1],p[i+2]) }
        case "B":
            guard v.count==7,((precise ? 0.25 : 1.0)...limit).contains(v[6]) else {
                throw DirectionFailure("B 笔触需要起点、控制点、终点和中段宽度，共七项。当前 \(v.count) 项，宽度上限 \(Int(limit))。")
            }
            let a=Vec2(v[0],v[1]),b=Vec2(v[2],v[3]),c=Vec2(v[4],v[5])
            let length=a.distance(to:c)
            // A perpendicular tangent is valid. Reversing along the
            // chord would fold one of the two tapered rails across itself.
            let left=(b-a).dot(c-a),right=(c-b).dot(c-a)
            guard length>=max(3,v[6]),precise ? left>=0 && right>=0 : left>0 && right>0 else {
                throw DirectionFailure("B 笔触两端距离 \(DirectorInk.coordinate(length))，需至少 3 且不短于笔宽 \(DirectorInk.coordinate(v[6]))。控制点投影需在两端之间，转折较大可拆成两笔或用 M/Q 闭合轮廓。")
            }
            // At t=1/2 the quadratic handle contributes half of its
            // offset. Opposite offsets therefore give the requested width.
            let normal=(c-a).normalized.perpendicular*v[6]
            try emit("M",a)
            try emit("Q",b+normal,c)
            try emit("Q",b-normal,a)
        case "A":
            guard v.count==6 else { throw DirectionFailure("A 绘制两端收尖的曲面。请给 x0 y0 x1 y1、上方高度和下方高度共六项。") }
            if precise {
                // x(t) is strictly monotone in either direction. The
                // curves therefore cannot exchange sides when either
                // height tends to zero. Preserve the issued winding.
                guard abs(v[2]-v[0])>=0.5,(0...(40*zoom)).contains(v[4]),(0...(40*zoom)).contains(v[5]),
                      v[4]+v[5]>=0.25 else {
                    throw DirectionFailure("A 的水平跨度为 \(abs(v[2]-v[0]))，需至少 0.5。上下高度 \(v[4])、\(v[5]) 各需 0…\(Int(40*zoom))，合计至少 0.25。高度写相对端点连线的距离。")
                }
            } else {
                guard v[2]-v[0]>=4,(1...40).contains(v[4]),(1...40).contains(v[5]) else { throw bad }
            }
            let left=Vec2(v[0],v[1]),right=Vec2(v[2],v[3])
            // The two cubic handles contribute 3/4 of the height at t=1/2.
            // Linear x along the chord keeps tilted lids from crossing.
            let a=left.lerp(right,1.0/3),b=left.lerp(right,2.0/3)
            let upper=Vec2(0,v[4]*4/3),lower=Vec2(0,v[5]*4/3)
            try emit("M",left)
            try emit("C",a-upper,b-upper,right)
            try emit("C",b+lower,a+lower,left)
        case "E":
            let radius:Double=wide ? (precise ? 1260 : 900) : canvas == .prop ? 220 : min(480,80*zoom)
            let small=precise ? 0.25 : 2.0
            guard v.count==4,(small...radius).contains(v[2]),(small...radius).contains(v[3]) else {
                throw DirectionFailure("E 笔触需中心坐标和两个半径，半径范围 \(small)…\(Int(radius))。")
            }
            let center=Vec2(v[0],v[1])
            let x=Vec2(v[2],0),y=Vec2(0,v[3])
            let axes=[x,y,x * -1,y * -1]
            try emit("M",center+x)
            for i in axes.indices {
                let a=axes[i],b=axes[(i+1)%4]
                try emit("C",center+a+b*Shapes.kappa,center+b+a*Shapes.kappa,center+b)
            }
        default:
            // S already closes at the first knot. Some drafts spell out the
            // seam in full. Only this exact alias defines the same polygon.
            if precise,v.count>=10,v.count%2==0,v[0]==v[v.count-2],v[1]==v[v.count-1] {
                v.removeLast(2)
            }
            guard (8...24).contains(v.count),v.count%2==0 else { throw bad }
            let points=stride(from:0,to:v.count,by:2).map { Vec2(v[$0],v[$0+1]) }
            let count=points.count
            let axis=points[1]-points[0]
            guard Set(points).count==count,
                  points.dropFirst(2).contains(where:{ axis.perpendicular.dot($0-points[0]) != 0 }) else { throw bad }
            // Limit the shared tangent independently on each axis. At a
            // local extremum it must flatten instead of overshooting a cuff
            // or the ground. Keep the same handle on either side of a knot.
            func slope(_ a:Double,_ b:Double) -> Double {
                guard a*b>0 else { return 0 }
                return (2*a*b/(a+b))/3
            }
            let handles=points.indices.map { i -> Vec2 in
                let a=points[i]-points[(i+count-1)%count]
                let b=points[(i+1)%count]-points[i]
                return Vec2(slope(a.x,b.x),slope(a.y,b.y))
            }
            try emit("M",points[0])
            for i in points.indices {
                let j=(i+1)%count
                try emit("C",points[i]+handles[i],points[j]-handles[j],points[j])
            }
        }
        return result+" Z"
    }
}

struct DirectorDrawing:Decodable {
    static let timedArmInstruction = "\nFor this actor's wave, include a separate 近臂 piece pivoted at the shoulder."
    static func requireArm(_ needed:Bool, in parts:[DirectorPart]) throws {
        if needed && !parts.contains(where:{ $0.joint == "近臂" }) {
            throw DirectionFailure("定时挥手需要独立的近臂部件，转轴位于肩部。")
        }
    }

    struct Piece:Decodable {
        // Native ledger used by finishing and archiving. The drawing
        // channel can only write checked opaque gradations to base paths.
        var washes:[DirectorFinish.Band]? = nil
        private(set) var baseShading:[DirectorFinish.Band]?
        var inkMovement:DirectorInk.Movement? = nil
        private enum ActingKeys:String,CodingKey { case movement,shading }
        let part:String
        var x:Int
        var y:Int
        var paths:[String]
        // Optional elbow/knee, wrist/ankle, and palm/toe endpoint in absolute art coordinates.
        var limb:[Int]?
        var embrace:[Int]? = nil
        struct Trail:Codable,Sendable {
            let points:[Int]
            let flex:Int?
            let keys:[[Int]]?
            private enum CodingKeys:String, CodingKey { case points, flex, keys }
            init(points:[Int],flex:Int?,keys:[[Int]]?=nil) {
                self.points=points; self.flex=flex; self.keys=keys
            }
            init(from decoder: Decoder) throws {
                let box=try decoder.container(keyedBy:CodingKeys.self)
                points=box.whole(.points) ?? []
                if decoder.userInfo[DirectorInk.key] is DirectorInk || box.contains(.keys) {
                    guard [4,6].contains(points.count),!box.contains(.flex),
                          let angles=try? box.decode([[Int]].self,forKey:.keys) else { throw DirectorPart.Trail.invalid }
                    try DirectorPart.Trail.check(angles,count:points.count/2,shots:1440)
                    keys=angles
                    flex=nil
                } else {
                    keys=nil
                    flex=(try? box.decode(Int.self,forKey:.flex)) ?? 60
                }
            }
        }
        var trail:Trail? = nil

        var cel:[Int]? = nil
        var hair:[[Int]]? = nil
        var fingers:[[Int]]? = nil
        var eyeGroups:[[Int]]? = nil
        var faceMap:DirectorDrawing.FaceMap?
        private(set) var declaresFingers = false
        private(set) var declaresEyeGroups = false
        // This flag is derived from the request channel, never from JSON.
        var directPaths = false
        // A commission may keep the other parts while a damaged path list
        // is redrawn. No object with an outstanding issue can be staged.
        private(set) var inkFailure:String?
        // A malformed motion payload is the last element decoded
        // after its art. A repair may only clear this precise failure.
        private(set) var pendingMotion=false
        private(set) var pendingTrail=false

        mutating func registerTrail(points:[Int],keys:[[Int]]) throws {
            guard directPaths,!paths.isEmpty,["衣带","尾"].contains(part),inkMovement==nil,
                  limb==nil,embrace==nil,inkFailure==nil || pendingTrail,
                  [4,6].contains(points.count) else { throw DirectorPart.Trail.invalid }
            try DirectorPart.Trail.check(keys,count:points.count/2,shots:1440)
            trail=Trail(points:points,flex:nil,keys:keys)
            pendingTrail=false
            inkFailure=nil
        }
        private(set) var pendingGround:String?
        mutating func reviseGround(_ next:DirectorInk.Ground?) throws {
            guard part=="躯干",directPaths,pendingGround != nil || ground != nil else { throw DirectorInk.Ground.invalid }
            ground=try next?.compiled()
            pendingGround=nil
        }
        mutating func registerMovement(_ motion:DirectorInk.Movement) throws {
            guard directPaths,!paths.isEmpty,DirectorPartLayout.freeOwner(part) != nil,
                  inkFailure==nil || pendingMotion,motion.mount==nil,motion.joins==nil,
                  motion.displacementUnit==nil,motion.run==nil else {
                throw DirectionFailure("只有带编号的独立层可交 movement，省略 mount、joins、run 和 displacementUnit。")
            }
            try motion.check(paths.count,shots:1440)
            inkMovement=motion
            pendingMotion=false
            inkFailure=nil
        }
        var underpaint:[String]? = nil
        var ground:DirectorInk.Ground? = nil
        var portrait:DirectorPortrait? = nil
        private enum CodingKeys:String, CodingKey { case part, x, y, paths, limb, embrace, trail, cel, hair, fingers, eyeGroups, underpaint, ground, portrait, faceSurface, lips }
        init(part:String, x:Int, y:Int, paths:[String], limb:[Int]? = nil, embrace:[Int]? = nil, trail:Trail? = nil, cel:[Int]? = nil, hair:[[Int]]? = nil, fingers:[[Int]]? = nil, eyeGroups:[[Int]]? = nil) {
            self.part = part; self.x = x; self.y = y; self.paths = paths
            self.limb = limb; self.embrace = embrace; self.trail = trail; self.cel = cel; self.hair = hair; self.fingers = fingers; self.eyeGroups = eyeGroups
        }
        // A landmark in the wrong shape is a landmark the drawing does without,
        // not a failed drawing. On 2026-12-18 an actor's second drawing was
        // refused whole because "trail" held the points instead of an object.
        // A number the model wrote as -210.0 is still -210.
        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            part = try box.decode(String.self, forKey: .part)
            x = try box.whole(.x)
            y = try box.whole(.y)
            portrait = try box.decodeIfPresent(DirectorPortrait.self,forKey:.portrait)
            if let ink=decoder.userInfo[DirectorInk.key] as? DirectorInk {
                guard portrait==nil else { throw DirectorInk.required }
                directPaths=true
                let rows=try box.decode([String].self,forKey:.paths)
                let hidden=try box.decodeIfPresent([String].self,forKey:.underpaint)
                var compiled=[String]()
                var attachment="underpaint"
                var separateTrail=false
                do {
                    for row in rows { compiled.append(try ink.resolve(row,over:compiled)) }
                    underpaint=try hidden?.map(ink.compile)
                    if box.contains(.ground),try !box.decodeNil(forKey:.ground) {
                        attachment="ground"
                        guard part=="躯干" else { throw DirectorInk.Ground.invalid }
                        // This independent strip must not interrupt decoding
                        // of a signed colour or motion on the body itself.
                        do {
                            guard let plate=try? box.decode(DirectorInk.Ground.self,forKey:.ground) else {
                                throw DirectorInk.Ground.invalid
                            }
                            ground=try plate.compiled()
                        } catch let issue as DirectionFailure {
                            guard decoder.userInfo[DirectorInk.allowRedraw] as? Bool==true else { throw issue }
                            pendingGround=issue.message
                        }
                    }
                    let acting=try decoder.container(keyedBy:ActingKeys.self)
                    if acting.contains(.shading),try !acting.decodeNil(forKey:.shading) {
                        attachment="shading"
                        guard let shade=try? acting.decode([DirectorFinish.Band].self,forKey:.shading),shade.count<=8 else {
                            throw DirectionFailure("shading 请用不超过八组的数组。每组含路径起始号 first、数量 count 与 wash 对象。")
                        }
                        if !shade.isEmpty { baseShading=shade;washes=shade }
                    }
                    if box.contains(.trail),try !box.decodeNil(forKey:.trail) {
                        attachment="trail"
                        guard ["尾","衣带"].contains(part),(!box.contains(.limb) || (try? box.decodeNil(forKey:.limb))==true),
                              (!box.contains(.embrace) || (try? box.decodeNil(forKey:.embrace))==true) else { throw DirectorPart.Trail.invalid }
                        separateTrail = !acting.contains(.movement)
                        do { trail=try box.decode(Trail.self,forKey:.trail) }
                        catch let issue as DirectionFailure { throw issue }
                        catch { throw DirectorPart.Trail.invalid }
                    }
                    if acting.contains(.movement),try !acting.decodeNil(forKey:.movement) {
                        attachment="movement"
                        guard DirectorPartLayout.freeOwner(part) != nil else {
                            throw DirectionFailure("movement 归属错误。独立运动只绑定到带 +编号 的附加层，基础骨骼层由分镜控制。")
                        }
                        let track:DirectorInk.Movement
                        do { track=try acting.decode(DirectorInk.Movement.self,forKey:.movement) }
                        catch let issue as DecodingError {
                            let context:DecodingError.Context?
                            switch issue {
                            case let .dataCorrupted(c),let .keyNotFound(_,c),let .typeMismatch(_,c),let .valueNotFound(_,c):
                                context=c
                            @unknown default: context=nil
                            }
                            let path=context?.codingPath.compactMap { key -> String? in
                                if let i=key.intValue { return "[\(i)]" }
                                return DirectorInk.Movement.actorRepairKeys.contains(key.stringValue) || key.stringValue=="run" ? key.stringValue : nil
                            }.joined() ?? ""
                            #if ANIMUSE_GLM_LIVE
                            print("Online movement schema · \(path) · expected integer arrays")
                            #endif
                            throw DirectionFailure("movement 格式不符 "+path+"。每条 keys 只用整数。按镜头和时间排列。opacity 是另列的一维整数数组。pivot 是两个或四个整数。")
                        }
                        guard track.mount==nil,track.joins==nil else { throw DirectionFailure("movement.mount 仅用于场景图层。") }
                        guard track.displacementUnit==nil else {
                            throw DirectionFailure("角色原画使用实际坐标的位移，不填写 displacementUnit。")
                        }
                        try track.check(rows.count,shots:1440)
                        inkMovement=track
                    }
                } catch let issue as DirectionFailure {
                    guard decoder.userInfo[DirectorInk.allowRedraw] as? Bool==true else { throw issue }
                    let site=compiled.count==rows.count ? attachment : "paths[\(compiled.count)]"
                    pendingMotion=site=="movement" && DirectorPartLayout.freeOwner(part) != nil
                    pendingTrail=site=="trail" && separateTrail
                    inkFailure=site+" · "+issue.message
                    // These rows only guide a new request. The unresolved
                    // sheet is barred from validation, animation and save.
                }
                paths=compiled
            } else {
                if let portrait {
                    try portrait.check()
                    guard part=="头",try box.decodeIfPresent([String].self,forKey:.paths)?.isEmpty != false,
                          !box.contains(.eyeGroups),!box.contains(.limb),!box.contains(.hair) else { throw DirectorPortrait.invalid }
                    paths=[]
                } else { paths=try box.decode([String].self,forKey:.paths).map(DirectorPen.expand) }
                underpaint=try? box.decode([String].self,forKey:.underpaint)
            }
            limb = box.whole(.limb)
            embrace = box.whole(.embrace)
            cel = box.whole(.cel)
            hair = try? box.decode([[Int]].self,forKey:.hair)
            declaresEyeGroups = box.contains(.eyeGroups)
            eyeGroups = try? box.decode([[Int]].self,forKey:.eyeGroups)
            if directPaths,part=="头",let planes=try? box.decode([Int].self,forKey:.faceSurface),
               let marks=try? box.decode([Int].self,forKey:.lips) {
                faceMap = .init(faceSurface:planes,lips:marks)
            }
            declaresFingers = box.contains(.fingers) && (try? box.decodeNil(forKey:.fingers)) == false
            fingers = try? box.decode([[Int]].self,forKey:.fingers)
            if !directPaths {
                if let trail = try? box.decode(Trail.self, forKey: .trail) { self.trail = trail }
                else { trail = box.whole(.trail).map { Trail(points: $0, flex: 60) } }
            }
        }

        /// A layer is checked again after a local repair. A new eye or
        /// finger index may fall inside a previously accepted wash.
        private func fixedPigmentLimit(_ split:Int?) -> Int {
            var limit=min(paths.count,split ?? paths.count)
            for group in (eyeGroups ?? [])+(hair ?? [])+(fingers ?? []) {
                if let first=group.first { limit=min(limit,first) }
            }
            return limit
        }

        // A child follows its owner and cannot own a second skeleton.
        // Removing an inapplicable hint must preserve movement, pigment,
        // underpaint and all valid issued controls on this *same* layer.
        mutating func removeIndependentSkeleton() {
            limb=nil
            trail=nil
            embrace=nil
            hair=nil
            eyeGroups=nil
            fingers=nil
            declaresEyeGroups=false
            declaresFingers=false
        }

        // Insert behind the current paint, so a bridge between local
        // strokes cannot replace the artist's lines, cuff, fingers or
        // highlights. Rebase all indices into the original artwork.
        /// Eligible extents come from actual art and its own axis. A gap
        /// below a high pivot can exceed a constant expansion of the coat.
        struct BridgeSite {
            let base:VectorArt
            let box:Rect

            init?(_ piece:DirectorDrawing.Piece,anchor:Vec2?) {
                let art=DirectorPart("",0,0,piece.paths.joined(separator:"\n")).art
                let bounds=DirectorInk.paintBox(art.shapes)
                guard !bounds.isEmpty else { return nil }
                let margin=max(8,min(20,max(bounds.width,bounds.height)*0.12))
                var limit=Rect(minX:bounds.minX-margin,minY:bounds.minY-margin,
                               maxX:bounds.maxX+margin,maxY:bounds.maxY+margin)
                if let anchor {
                    let reach=min(54,max(20,bounds.height*0.38))
                    let x=max(bounds.minX-reach,min(bounds.maxX+reach,anchor.x))
                    let y=max(bounds.minY-reach,min(bounds.maxY+reach,anchor.y))
                    limit=limit.union(Rect(minX:x-8,minY:y-8,maxX:x+8,maxY:y+8))
                }
                base=art
                box=limit
            }

            var limits:[Int] {
                [Int(ceil(box.minX)),Int(ceil(box.minY)),Int(floor(box.maxX)),Int(floor(box.maxY))]
            }
        }

        mutating func bridgeInk(_ marks:[String],anchor:Vec2?,layer:Int,source:[String]) throws {
            guard ["躯干","近臂","远臂","近腿","远腿"].contains(part),
                  directPaths,!paths.isEmpty,inkMovement==nil,inkFailure==nil,
                  eyeGroups==nil || eyeGroups?.isEmpty==true,(1...4).contains(marks.count),
                  paths.count+marks.count<=DirectorDrawing.mostContours,baseShading==washes,
                  let site=BridgeSite(self,anchor:anchor) else {
                throw DirectionFailure(part+" 无法插入底层补笔，需重交该层的原始路径和绑定。",redraw:.parts([part]))
            }
            let ink=DirectorPart("",0,0,marks.joined(separator:"\n")).art
            guard ink.shapes.count==marks.count else {
                throw DirectionFailure(part+" 共有 \(marks.count) 笔接缝，只有 \(ink.shapes.count) 笔能组成有效闭合面。")
            }
            // An accent may touch another bridge mark. Prove a continuous
            // route to existing paint in either order, preserving all ink.
            let rings=ink.shapes.map { LiveCloth.polygon($0) }
            let limit=site.box
            guard rings.count==source.count else { throw DirectorInk.required }
            var faults=[DirectorLineFault]()
            for (i,ring) in rings.enumerated() {
                let box=Rect.bounding(points:ring)
                if box.isEmpty || box.minX<limit.minX || box.minY<limit.minY ||
                    box.maxX>limit.maxX || box.maxY>limit.maxY {
                    let extent=[box.minX,box.minY,box.maxX,box.maxY].map(DirectorInk.coordinate)
                    let why=part+" 接缝第 \(i+1) 笔外边界 ["+extent.joined(separator:", ")+"]，允许的原稿范围 \(site.limits)。按笔宽留出边距，与原有底色相接。"
                    faults.append(.init("seams.\(layer).paths",source,i,why,part+" 原稿 [左,上,右,下] \(site.limits)"))
                }
            }
            if !faults.isEmpty {
                var problem=DirectionFailure(faults.map(\.reason).joined(separator:"\n"))
                problem.seamBrush=faults
                throw problem
            }
            func intersects(_ ring:[Vec2],_ filled:(Vec2)->Bool) -> Bool {
                guard var a=ring.last else { return false }
                for b in ring {
                    let count=max(1,min(180,Int(ceil(a.distance(to:b)))))
                    if (0...count).contains(where:{ filled(a.lerp(b,Double($0)/Double(count))) }) { return true }
                    a=b
                }
                return false
            }
            var joined=site.base
            var missing=Array(rings.indices)
            let contains=ink.shapes.map { DirectorDrawing.Retouch.paintCoverage(.init(shapes:[$0]),tolerance:0.5) }
            while !missing.isEmpty {
                try Task.checkCancellation()
                let matches=DirectorDrawing.Retouch.paintCoverage(joined,tolerance:0.5)
                guard let slot=missing.firstIndex(where:{ i in
                    intersects(rings[i],matches) || joined.shapes.contains(where:{ shape in
                        LiveCloth.polygon(shape).contains(where:contains[i])
                    })
                }) else {
                    let addresses=missing.map { String($0+1) }.joined(separator:"、")
                    throw DirectionFailure(part+" 的第 "+addresses+" 笔与原有色面断开。请在实测色面内落笔并连接到关节，不能只画一个浮点。")
                }
                joined.shapes.append(ink.shapes[missing.remove(at:slot)])
            }
            func shifted(_ group:[Int]) throws -> [Int] {
                guard let first=group.first,paths.indices.contains(first) else {
                    throw DirectionFailure(part+" 现有色组笔号越界，须重新提交该层。",redraw:.parts([part]))
                }
                return [first+marks.count]+group.dropFirst()
            }
            cel=try cel.map(shifted)
            fingers=try fingers?.map(shifted)
            hair=try hair?.map(shifted)
            baseShading=try baseShading?.map { band in
                _=try band.indices(paths.count)
                return .init(first:band.first+marks.count,count:band.count,wash:band.wash)
            }
            washes=baseShading
            paths=marks+paths
            try checkShading()
        }

        func mayGrade(_ slot:Int,before split:Int?) -> Bool {
            guard directPaths,paths.indices.contains(slot),slot<fixedPigmentLimit(split),
                  cel?.first != slot,baseShading==washes else { return false }
            let bands=baseShading ?? []
            var replacing=false
            for band in bands {
                guard let ids=try? band.indices(paths.count) else { return false }
                if ids.contains(slot) {
                    // Never change a neighbouring mark in a shared band.
                    guard band.first==slot,band.count==1,!replacing else { return false }
                    replacing=true
                }
            }
            return replacing || bands.count<8
        }

        mutating func grade(_ slot:Int,before split:Int?,wash:DirectorFinish.Wash) throws {
            guard mayGrade(slot,before:split) else { throw DirectorInk.required }
            var bands=baseShading ?? []
            if let i=bands.firstIndex(where:{ $0.first==slot && $0.count==1 }) {
                bands[i] = .init(first:slot,count:1,wash:wash)
            } else { bands.append(.init(first:slot,count:1,wash:wash)) }
            baseShading=bands
            washes=baseShading
            try checkShading(before:split)
        }

        func checkShading(before split:Int?=nil) throws {
            guard let initial=baseShading else { return }
            let limit=fixedPigmentLimit(split)
            var used=Set<Int>()
            if let slot=cel?.first { used.insert(slot) }
            for band in initial {
                do {
                    let span=try band.indices(limit)
                    guard band.wash.to != nil,(band.wash.alpha ?? 100)==100,(band.wash.end ?? 100)==100,
                          used.isDisjoint(with:span) else {
                        throw DirectionFailure("底色需完全不透明，写 to 色，不可重复，也不能与 cel 共用路径。")
                    }
                    var test=VectorShape(fillHex:"#000000",commands:[])
                    try band.wash.paint(&test)
                    used.formUnion(span)
                } catch let issue as DirectionFailure {
                    throw DirectionFailure("\(part) 的 shading 仅可覆盖眼、活动发束和手指之前的底稿。"+issue.message,redraw:.parts([part]))
                }
            }
        }

        func eyes() -> [DirectorPart.EyeGroup]? {
            guard part == "头",let eyeGroups,(1...2).contains(eyeGroups.count),
                  eyeGroups.allSatisfy({ $0.count == 4 }) else { return nil }
            return eyeGroups.map { .init(first:$0[0],eye:$0[1],brow:$0[2],pupil:$0[3],inkBounds:directPaths ? true : nil) }
        }

        func digits(offset:Int = 0) -> [DirectorPart.Finger]? {
            guard let fingers,fingers.count == 5 else { return nil }
            return fingers.compactMap { row -> DirectorPart.Finger? in
                guard row.count == 6,(-240...240).contains(row[2]),(-240...240).contains(row[4]),
                      (-999...999).contains(row[3]),(-999...999).contains(row[5]) else { return nil }
                return .init(first:row[0],count:row[1],base:Vec2(Double(row[2]),Double(row[3])+Double(offset)),
                             tip:Vec2(Double(row[4]),Double(row[5])+Double(offset)))
            }
        }

        func locks(offset:Int = 0) -> [DirectorPart.HairLock]? {
            guard part == "头",let hair,(1...3).contains(hair.count) else { return nil }
            return hair.compactMap { row -> DirectorPart.HairLock? in
                guard row.count == 7,(-240...240).contains(row[2]),(-240...240).contains(row[4]),
                      (-999...999).contains(row[3]),(-999...999).contains(row[5]) else { return nil }
                return .init(first:row[0],count:row[1],root:Vec2(Double(row[2]),Double(row[3])+Double(offset)),
                             tip:Vec2(Double(row[4]),Double(row[5])+Double(offset)),flex:row[6])
            }
        }
    }
    var pieces:[Piece]

    static let mobileInstruction="""
    Keep the actual pivot on painted material. A numbered part overlaps its owner and has movement with keys [shot,percent,dx,dy,degrees,scalePercent]. Use 2–8 integer rows per animated shot in increasing order from 0 to 100 percent, travel up to ±160, scale 25–200. For bending you can give pivot [fixedX,fixedY,freeX,freeY] in actor space. Optional opacity inside movement is a list of 0–100 strengths, one per key. For a separate flexible 衣带 or 尾 use trail instead of movement. Supply points as 2–3 pairs of absolute x,y after the root flattened into one array, and keys [shot,percent,delta1,delta2] plus delta3 for three segments. Each local angle is an integer from -90 to 90 degrees relative to the resting bend. Supply actual changes on the approved shots, starting at 0 and ending at 100, and preserve earlier holds. Never repeat the moving paint on the stationary layer.
    """
    static let eyeInstruction = """
    For visible open eyes on a speaking OR silent actor, add "eyeGroups" on the 头 piece. One row per visible eye, one or two rows. Each row is [first,E,B,P]. Draw that complete eye in E consecutive paths (1–9), immediately followed by B brow paths (1–2) above it. first is the zero-based path index on 头. P counts the final 1–5 moving eye paths (iris first, then any internal colour planes, pupil or reflections you paint), or 0 with no movable pupil. The immediately preceding contour is their eye white. Place the opening on the actual exposed facial planes, not over the hair. Any deliberately overlapping fringe belongs above it. Set the iris centre inside the opening. Let the upper and lower lids shape that opening according to the expression. They can cover a portion of the full iris. White all around can read as surprise. Groups must be disjoint from hair and each other. Match eye height and placement across views. Omit for rear views or no exposed eyes. Two exposed eyes ALWAYS use two eyeGroups even when mouths are requested. A speaking profile with ONE eye can instead use faceInk.
    """
    static let fingerInstruction = """
    Decide the hand pose from the story. Draw the complete contours of fingers even when grouped in a simplified silhouette. Only add the optional fingers rig when all five digits move independently, are fully visible and can be indexed reliably. For a gripping, obscured or relaxed hand, omit fingers and articulate the wrist and palm via limb. For a fully open hand on 近臂 or 远臂 draw the palm separately from five tapered fingers, shorter opposing thumb and little finger, longest middle finger. On that arm include "fingers" with exactly five rows in thumb, index, middle, ring, little order. Each row is [first,count,baseX,baseY,tipX,tipY] using integers. first is the zero-based path index of one complete finger, count 1–3 includes only its adjacent nail or highlights. Use distinct knuckles inside the palm, tips inside their contours, length 5–55 units. Never include sleeve, palm or another finger. Use the same absolute stage coordinates as the saved arm. Omit if fingers cannot be separated or anatomy differs. For new story drawings, paint the intended hand pose. Independent curls use the supplied finger keys, and contact places the palm.
    """
    static let hairInstruction = """
    On 头 only, if this design has loose hair you intend to animate, you can paint 1–3 independently moving groups. Keep the contours belonging to each group together. Include optional "hair":[[first,count,rootX,rootY,tipX,tipY,flex]] on that piece. Each row specifies a zero-based path index, 1–5 consecutive contours belonging solely to that lock, scalp attachment and free end in absolute coordinates inside the lock, then flexibility 1–100. Draw locks at least 22 units long. Never include skin, scalp mass, eye, brow or mouth paths. No overlap of indices. Omit for rigid hairstyles.
    """
    static let instructions = """
    Draw ONE original full-body character for hand-drawn 2D animation, in layers, facing the requested direction. Choose the viewing angle to suit the story unless an angle or binding view is specified. Draw the head, neck, shoulders, hands and pelvis from one coherent viewpoint. JSON only.
    Return an object containing "pieces", a flat array of objects with keys part (string), x and y (integer joint coordinates), and paths (array of coloured paths).
    Use 4-9 base pieces in painter order with unique names from 远腿,远臂,尾,躯干,头,近腿,近臂,衣带,饰物 including 躯干 and 头.
    Design any number of additional forms within 24 total pieces. Give each independently painted attachment a part ID made from its existing base name, a literal plus sign and a number 1–24, for instance 头+1 or 躯干+2. The ID attaches your own paths to that base, it selects no image. The number does NOT determine depth. Old named attachment IDs are accepted when already present on a supplied model sheet. Never name a new layer after an object.
    If an element has its own changing shape or position relative to the actor, put it in its own numbered layer. Draw the layer at rest overlapping its owner. You can animate up to four such layers right here, or in the final ink pass. For a visible change that contributes to the performance, including a fleeting mark on the face, draw that change separately. You decide the marks, the strokes that share one timing and when each is visible.
    On a numbered layer with a movingInk commitment, movement is required. Otherwise include it only on numbered layers you move. Use a JSON object with a keys array, six integers per row [shot,percent,dx,dy,degrees,scalePercent], shot 1-based from the supplied beat list, 2–8 ordered rows per affected shot from 0 to 100 percent. dx,dy relative to your drawing within ±160, clockwise degrees, scale 25–200 (100 unchanged). Optional pivot [x,y] or [fixedX,fixedY,freeX,freeY] in actor space. For exposure changes add opacity inside movement, one 0–100 integer per key. The first opacity holds before your first key. The last pose holds through unlisted shots. Never move the base head or torso this way. No run. Omit movement when the layer should stay still.
    Preserve physical connections throughout a swing. Two separated roots in one piece will rotate around ONE shared pivot. If they bend independently, choose separate numbered pieces, or give movement.pins as 1–4 [x,y,radius] controls around the mobile ends with an extra dx,dy pair per pin on EVERY key. Positions in original drawing units. Keep displacement below half the radius, sum of overlapping displacement/radius below 0.6. Only for a deliberate story-motivated occlusion by a numbered head attachment, list the affected shot numbers in movement.overEyes. Otherwise keep exposed eyes legible.
    Use a single flat pieces array, back to front in the exact painter order you want on screen. Decide which layers pass behind or cover others in this view. Overlap each attachment with its base, and use part,x,y,paths and optional cel and movement on the attachment. For a movingInk commitment supply its keys in this pass. Its x,y are inside its own drawing. It shares the owner's motion and skin. Keep all joint and acting controls on base pieces and leave required facial features and contacts visible.
    If ground contact or a cast shadow is visible, paint it yourself. Only on 躯干, optionally include "ground" with keys paths (1–6 coloured closed contours) and opacity (one integer percent 1–100 shared by all paths, OR an array of integer percentages 1–100 in the exact order of paths). This separate plate follows the actor along the floor behind the body. Local floor coordinates x -240…240, y -96…96 with the floor line at 0. Match the actual stance, chosen light and view. A contact shadow must reach the actual sole of a planted foot. Only for intentional separation such as a reflection or separate patch of light, include "detached":true inside ground. Omit for no floor paint. No automatic shadow is added.
    Draw complete underlying forms. On a torso, leg or arm with a hidden gap, optionally draw the missing paint with "underpaint" on the body piece (1–4 extra closed path strings, same solid colours as that piece, fully behind the later artwork). These paths are separate from the indexed paths array. Omit if already complete.
    Use ASCII JSON punctuation. Write each path on a single line in one quoted string. Separate paths and pieces with commas.
    For base pieces: Use x,y as the rotation pivot at the attachment joint, inside the bounds of that piece's own contours. Do not put the pivot on a different piece or outside the artwork. ALL path coordinates absolute world units: horizontal -240..240 centered at 0, top -520, feet y=0, y grows down. Overlap joints. For each arm or leg you can accurately articulate, include a piece-level "limb":[hingeX,hingeY,tipX,tipY] (elbow/wrist or knee/ankle), integers inside that part's own bounds. For the bind pose, preserve the character's own line of action and the weight of this moment. Elbows and knees can bend. Each bone must measure at least 8 units. Two successive bones may turn by up to 90 degrees without folding back. Check how the near and far limbs separate and overlap in this view. For a biped that crouches or walks, prefer explicitly articulated near and far legs with six limb integers (knee, ankle, toe), aligned ground contacts and naturally bent knee direction. Do not invent landmarks on unsupported anatomy. For an independently articulated hand or foot, optionally append two integers endX,endY to limb (six integers total), the palm or toe endpoint inside the same piece. Its segment must be at least 8 units long, not fold backwards, and the two hinge transitions must be distinct. A right-angle ankle is allowed. Use four integers if unsure; never invent a hand or foot. Omit the field when the anatomy is uncertain or the piece is not an arm/leg. Do not invent joints. For an embrace-ready character, include six limb integers on BOTH arms and optionally a torso-only "embrace":[upperX,upperY,lowerX,lowerY] with two actual contact landmarks on the facing-side upper and lower torso inside its contours, separated vertically by at least 12 units. Omit if uncertain. Use up to 144 paths for this drawing. Allow room for linework. A path can be a filled plane or an open pressure stroke. Begin each with six RGB hex digits and a space. For an M fill use M x y followed by L x y, Q cx cy x y or C cx cy cx cy x y, finish Z. Keep spaces between numbers.
    Plan the whole figure on this 520-unit board before committing ink. Use your design's proportions to locate the head, jaw, line of action, shoulders, ribcage, pelvis and loaded foot. Check their relative scale in projection. Where human, connect jaw to shoulder through the visible turn of the neck and collar. Let the contour change direction as underlying structure and fabric tension change, including at the wrist. Preserve deliberate shape exaggeration and perspective.
    Match the approved art direction and anatomy. Construct the visible surfaces and distinctive silhouette from the design, maintaining perspective, material and the intended focus. Give moving parts enough clearance to read through the shot.
    For cel-shaded art only, optionally add one "cel":[pathIndex,angle,edge,depth] to a piece for its largest hair, coat or fabric fill. Example [0,120,65,20] shades path 0 towards bottom left. Index is zero-based, angle 0–359 degrees clockwise from right, shadow starts at 40–85 percent, darkens 8–32 percent. Use a consistent light direction. Omit for flat art, ink lines, eyes, skin, small accents or already shaded areas.
    \(DirectorPen.instructions)
    \(hairInstruction)
    \(eyeInstruction)
    \(fingerInstruction)
    If you want a flexible strip on a separate 衣带 or 尾 layer, supply trail with points and keys. The pivot x,y is its root. points = 4 or 6 integers, the absolute x,y pairs at the end of each successive segment. Keep them inside this layer, same length and no-fold rules as limb. keys = rows [shot,percent,rootDegrees,secondDegrees] plus thirdDegrees for three segments. Use signed integer rotations from rest about each local joint, ±90°, including rest bends stay within ±135°. List 2–12 rows from 0 to 100 in time order for each moving shot, shot numbers start at 1. Unlisted shots hold the drawn pose. Omit flex, limb and embrace on that layer. No automatic sway.
    """
    /// Only requested for a speaking lead, in the very same drawing request.
    /// A planner may supply vector artwork, never the line/voice or permission.
    struct Speaking: Decodable {
        var pieces: [Piece]
        private(set) var mouths: [[String]]
        private var faceInk: [Int]?
        private var pupilInk: Int?
        private(set) var expressionInk:[String:String]?
        private var jawInk:[Int]?
        var eyeBoundary:Int? {
            guard let faceInk,faceInk.count==2,DirectorPart.EyeGroup.eyeCounts.contains(faceInk[0]),(1...2).contains(faceInk[1]),
                  let n=pieces.first(where:{ $0.part=="头" })?.paths.count else { return nil }
            let first=n-faceInk[0]-faceInk[1]
            return first>0 ? first : nil
        }
        mutating func reindexChin(before:Int,oldCount:Int,by delta:Int) {
            jawInk=jawInk?.map { ($0>=before && $0<oldCount) ? $0+delta : $0 }
        }
        private enum CodingKeys: String, CodingKey { case pieces, mouths, faceInk, pupilInk, expressionInk, jawInk }
        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy:CodingKeys.self)
            pieces = try box.decode([Piece].self,forKey:.pieces)
            if let ink=decoder.userInfo[DirectorInk.key] as? DirectorInk {
                do {
                    let rows=try box.decode([[String]].self,forKey:.mouths)
                    guard rows.count==4,rows.allSatisfy({ (1...4).contains($0.count) }) else {
                        throw DirectionFailure("mouths 必须有四组由闭到开的口型，每组用 1–4 笔。")
                    }
                    mouths=try rows.map { try $0.map(ink.compile) }
                } catch {
                    guard decoder.userInfo[DirectorInk.allowRedraw] as? Bool==true else { throw error }
                    mouths=[]
                }
            } else { mouths=try box.decodeIfPresent([[String]].self,forKey:.mouths) ?? [] }
            // A missing or malformed hint must not trigger another art
            // request or invalidate otherwise usable legacy artwork.
            faceInk = try? box.decode([Int].self,forKey:.faceInk)
            pupilInk = try? box.decode(Int.self,forKey:.pupilInk)
            let accents=try? box.decode([String:String].self,forKey:.expressionInk)
            if let ink=decoder.userInfo[DirectorInk.key] as? DirectorInk {
                expressionInk=try accents?.mapValues(ink.compile)
            } else { expressionInk=accents }
            jawInk = try? box.decode([Int].self,forKey:.jawInk)
            if let boundary=eyeBoundary,let head=pieces.first(where:{ $0.part=="头" }) {
                try head.checkShading(before:boundary)
            }
        }
        /// A new exposure sheet replaces all controls indexed into the
        /// old head atomically, including skin details and the four cels.
        mutating func replaceHead(at index:Int,with plate:Piece,eyes:[[Int]],lips:[[String]],
                                  jaw:[Int]?,expression:[String:String]?) {
            var revised=plate
            if eyes.count==1 {
                faceInk=[eyes[0][1],eyes[0][2]]
                pupilInk=eyes[0][3]
                revised.eyeGroups=nil
            } else {
                faceInk=nil
                pupilInk=nil
                revised.eyeGroups=eyes
            }
            jawInk=jaw
            expressionInk=expression
            mouths=lips
            pieces[index]=revised
        }
        mutating func setMouthCels(_ rows:[[String]]) throws {
            mouths=try rows.map { try $0.map(DirectorInk.character.compile) }
        }
        mutating func register(_ transform:DirectorInk.Registration) {
            pieces=pieces.map(transform.registered)
            mouths=mouths.map { $0.map(transform.path) }
            expressionInk=expressionInk?.mapValues(transform.path)
        }
        static let instructions = """
        Leave the mouth out of the head artwork. Add a second top-level JSON field named "mouths".
        This is an array of FOUR arrays of 1-4 path strings each, in order closed, slight, open, wide.
        Use the same path grammar and absolute stage coordinates as pieces. All four mouth poses
        must share a center inside the head, at least 4 units wide, increasing positive heights,
        smaller than 65% head width and 40% head height. No words, audio or unrequested fields.
        """
        static let actingInstructions = """
        Speech is independent of eye count. Keep both eyes in 头.eyeGroups when both are visible.
        Only for a profile with ONE exposed eye you may use top-level "faceInk":[E,B] INSTEAD of eyeGroups.
        The last E+B paths of 头 must then be ONE complete visible eye (E=1-9 contours,
        including pupil and glint), then its eyebrow (B=1-2). Place both entirely
        inside the face above all mouths. Omit faceInk for any other design.
        With faceInk, optional top-level pupilInk counts the final 1-5 eye
        contours moving together. Paint the iris first in this group. Centre
        it well inside the preceding white. Omit pupilInk if unsure.
        """

        static let expressionInstructions = """
        For a visible acting profile with faceInk, also draw optional top-level "expressionInk".
        Each key holds ONE small closed path string in the same absolute coordinates. Draw "cheek"
        as a tapered curved cheek fold behind the mouth corner, "nostril" as a tiny nose wing
        shadow between eye and lip near the nose tip, "chin" as a short curved shadow below
        the widest mouth, and "tear" as a thin pale wet highlight just below the lower lid.
        Use this actor's own palette. These are separate expression drawings. Never bake them
        into the resting head or mouths. Leave room for motion, keep them entirely on the face,
        clear of every eye, mouth and each other. Omit any mark without sufficient room.
        For an exposed profile chin, add optional top-level "jawInk": an array of 1–4 distinct
        zero-based path indices in 头. Mark all broad face fills forming the chin silhouette,
        including its outer ink. Each must extend from the eye through the lips, with a curved
        bottom anchor or handle below the mouth. Keep the neck, hair and facial marks separate.
        Omit jawInk for a covered chin or if the contour indices are uncertain.
        You may add a separate "strain" contour to expressionInk: one taut angular alternative
        to the cheek fold for an outburst or suppressed sob. Keep it in the same cheek area.
        """

        // Store only plain paint and the short command stream. No provider
        // metadata, animation, skeletal references or extra scene layers.
        struct Accent:Codable {
            let fill:String
            let commands:[PathCommand]

            init(_ shape:VectorShape) {
                fill=shape.fillHex
                commands=shape.commands
            }

            var shape:VectorShape { VectorShape(fillHex:fill,commands:commands) }

            var valid:Bool {
                guard DirectorCelPaint.rgb(fill) != nil,(4...32).contains(commands.count),
                      case .move(_)? = commands.first,commands.last == .close,
                      commands.dropFirst().dropLast().allSatisfy({ command in
                          switch command { case .line,.quad,.cubic: return true; default: return false }
                      }) else { return false }
                let points=PointEditing.points(in:VectorArt(shapes:[shape]))
                return points.allSatisfy { abs($0.position.x)<=1024 && abs($0.position.y)<=1024 } &&
                    DirectorIdentityAnchor.area(shape)>=0.75
            }
        }

        struct Guide: Codable {
            let eyes: Int
            let brows: Int
            var pupilInk: Int? = nil
            var accents:[String:Accent]? = nil

            var jawInk:[Int]? = nil

            static let channels=["cheek","nostril","chin","tear","strain"]
            var validAccents:Bool {
                guard let accents else { return true }
                return accents.count<=Self.channels.count &&
                    accents.allSatisfy { Self.channels.contains($0.key) && $0.value.valid }
            }

            func transformed(by matrix:AffineTransform) -> Self {
                var copy=self
                copy.accents=accents?.compactMapValues { ink in
                    let commands=VectorArt.transformed(ink.commands,by:matrix)
                    let fitted=Accent(VectorShape(fillHex:ink.fill,commands:commands))
                    return fitted.valid ? fitted : nil
                }
                return copy
            }
        }

        /// An inscribed polygon. Subdivide each Bézier by de Casteljau.
        /// Each socket subarc's handles must remain outside
        /// its chord. Thus it can be continuously replaced by the chord
        /// without crossing any interior point. Test every vertex against
        /// every chord as a convexity + winding guard, including reflections.
        struct PupilTravel {
            let firstShape:Int
            let radius:Double
            let margin:Double

            /// Half planes of the visible white. Keep support distances
            /// for every handle, so straight and curved edges use one
            /// containment test even on a reflected, foreshortened eye.
            struct Aperture {
                struct Edge {
                    let inward:Vec2
                    let room:Double
                    let reach:Double
                }
                let bounds:Rect
                let center:Vec2
                let edges:[Edge]

                // The far eye is foreshortened. Keep the same physical
                // paint inset but measure its extra vertical travel as
                // a fraction of the smaller projected dimension.
                var measuredTravel:Double { min(0.5,min(bounds.width,bounds.height)*0.022) }

                // The same half unit on each lid can erase a quarter
                // of a very narrow eye. Scale the safety strip with the
                // aperture, leaving a positive floor at every camera size.
                var fittedInset:Double { min(0.5,max(0.16,min(bounds.width,bounds.height)*0.035)) }

                init?(art:VectorArt, count:Int) {
                    guard DirectorPart.EyeGroup.movingCounts.contains(count), count < art.shapes.count else { return nil }
                    let first = art.shapes.count-count
                    let moving = PointEditing.points(in:VectorArt(shapes:Array(art.shapes.suffix(count))))
                    guard !moving.isEmpty, !Rect.bounding(points:moving.map(\.position)).isEmpty else { return nil }
                    let socket = art.shapes[first-1].commands
                    guard case .move(let origin)? = socket.first, case .close? = socket.last else { return nil }
                    var arcs = [[Vec2]](), cursor = origin
                    func split(_ points:[Vec2],_ depth:Int) {
                        if depth == 0 { arcs.append(points); return }
                        var left = [points[0]], right = [points[points.count-1]], level = points
                        while level.count > 1 {
                            level = zip(level,level.dropFirst()).map { ($0.0+$0.1)*0.5 }
                            left.append(level[0])
                            right.append(level[level.count-1])
                        }
                        split(left,depth-1)
                        split(Array(right.reversed()),depth-1)
                    }
                    // A control handle can be outside a lid even when
                    // the entire painted iris stays inside. Subdivide the
                    // moving curves exactly, using the convex hull of every
                    // child arc as a conservative continuous bound.
                    var hull=[Vec2]()
                    for shape in art.shapes.suffix(count) {
                        guard shape.strokeHex == nil || shape.strokeWidth == 0 else { return nil }
                        var root:Vec2?
                        for command in shape.commands {
                            switch command {
                            case .move(let p): root=p;cursor=p;hull.append(p)
                            case .line(let p): hull.append(p);cursor=p
                            case .quad(let c,let p): split([cursor,c,p],2);cursor=p
                            case .cubic(let a,let b,let p): split([cursor,a,b,p],2);cursor=p
                            case .close: if let root { cursor=root }
                            }
                        }
                    }
                    hull+=arcs.flatMap { $0 }
                    guard !hull.isEmpty else { return nil }
                    arcs.removeAll(keepingCapacity:true)
                    cursor=origin
                    for command in socket.dropFirst().dropLast() {
                        switch command {
                        case .line(let p): arcs.append([cursor,p]); cursor = p
                        case .quad(let c,let p): split([cursor,c,p],3); cursor = p
                        case .cubic(let a,let b,let p): split([cursor,a,b,p],3); cursor = p
                        default: return nil
                        }
                    }
                    if cursor != origin { arcs.append([cursor,origin]) }
                    let ring = arcs.map { $0[0] }
                    guard ring.count >= 3, Set(ring).count == ring.count else { return nil }
                    let centre = ring.reduce(Vec2.zero,+)/Double(ring.count)
                    bounds = Rect.bounding(points:ring)
                    center=Rect.bounding(points:moving.filter { $0.ref.shape==0 }.map(\.position)).center
                    var sides=[Edge]()
                    var orientation:Double?
                    for arc in arcs {
                        let a = arc[0], normal = (arc[arc.count-1]-a).perpendicular.normalized
                        let side = (centre-a).dot(normal)
                        let sign = side > 0 ? 1.0 : -1.0
                        guard abs(side) > 1e-6, orientation == nil || orientation == sign else { return nil }
                        orientation = sign
                        let inward = normal*sign
                        guard ring.allSatisfy({ ($0-a).dot(inward) >= -1e-8 }),
                              arc.dropFirst().dropLast().allSatisfy({ ($0-a).dot(inward) <= 1e-8 }) else { return nil }
                        var gap=Double.infinity
                        for point in hull { gap=min(gap,(point-a).dot(inward)) }
                        let reach=(center-a).dot(inward)-gap
                        sides.append(Edge(inward:inward,room:gap,reach:reach))
                    }
                    edges=sides
                }
            }

            init?(art:VectorArt,count:Int,allowClip:Bool=false) {
                if let exact=Self(contained:art,count:count) {
                    self=exact
                    return
                }
                guard DirectorPart.EyeGroup.movingCounts.contains(count),count<art.shapes.count,
                      allowClip || art.shapes.suffix(count).allSatisfy({ $0.liquidMode == .clip }),
                      let travel=DirectorInk.maskedTravel(art,count:count) else { return nil }
                firstShape=art.shapes.count-count
                margin=0
                radius=travel
            }

            private init?(contained art:VectorArt,count:Int) {
                guard let aperture=Aperture(art:art,count:count) else { return nil }
                let bounds=aperture.bounds
                let white=art.shapes[art.shapes.count-count-1]
                let projected=count==3 && white.gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid
                // A small but precisely registered eye can have less than
                // one full stage unit of free space. Use a physical margin
                // proportional to that actual opening while preserving the
                // existing conservative margin where there is room.
                let tight=aperture.edges.contains { $0.room<1 }
                let required=projected || tight ? aperture.measuredTravel : 0.5
                let fitted=projected ? art.pointTopology[art.shapes.count-count-1]=="MCCCCZ"
                    && aperture.edges.contains { $0.room<0.5+required } : tight
                let inset=fitted ? aperture.fittedInset : 0.5
                margin=inset
                var travel = min(6,bounds.width*0.14,bounds.height*0.18)
                for edge in aperture.edges {
                    travel=min(travel,edge.room-inset)
                    guard travel >= required else { return nil }
                }
                firstShape=art.shapes.count-count
                radius=travel
            }
        }

        /// Never guess anatomy from an artist's colours. Split only a
        /// declared contiguous tail, with all other painter order preserved.
        private func guide(_ shapes:[VectorShape], mouths:Rect, offset:Int) -> Guide? {
            guard let counts = faceInk, counts.count == 2, DirectorPart.EyeGroup.eyeCounts.contains(counts[0]),
                  (1...2).contains(counts[1]), shapes.count > counts[0]+counts[1] else { return nil }
            guard let source = pieces.first(where: { $0.part == "头" }),
                  source.paths.count > counts[0]+counts[1],
                  source.paths.suffix(counts[0]+counts[1]).allSatisfy({
                      DirectorDrawing.usableContour(DirectorDrawing.moved(contourAsWritten($0), by: offset))
                  }) else { return nil }
            let drawn=Array(shapes.dropLast(counts[1]).suffix(counts[0]))
            let moving=pupilInk.flatMap { DirectorPart.EyeGroup.movingCounts.contains($0) && $0<counts[0] ? $0 : nil } ?? 0
            let eye=source.directPaths ? DirectorInk.paintBox(Array(drawn.dropLast(moving))) : VectorArt(shapes:drawn).bounds
            let marks=Array(shapes.suffix(counts[1]))
            let brow=source.directPaths ? DirectorInk.paintBox(marks) : VectorArt(shapes:marks).bounds
            let head = VectorArt(shapes:Array(shapes.dropLast(counts[0]+counts[1]))).bounds
            let all = eye.union(brow).union(mouths)
            let space=eye.minY-brow.maxY
            let gap=source.directPaths ? DirectorPart.EyeGroup.clearance(Array(drawn.dropLast(moving)),marks,boxGap:space) : space
            guard !head.isEmpty, !eye.isEmpty, !brow.isEmpty,
                  head.contains(Vec2(all.minX,all.minY)), head.contains(Vec2(all.maxX,all.maxY)),
                  DirectorPart.EyeGroup.readableOpening(eye,drawn:drawn,moving:moving,direct:source.directPaths),
                  eye.width <= head.width*0.42, eye.height <= head.height*0.4,
                  brow.width <= head.width*0.55, brow.height <= head.height*0.22,
                  abs(brow.center.x-eye.center.x) <= max(eye.width,brow.width)*0.6,
                  gap >= 0, eye.maxY < mouths.minY else { return nil }
            let pupil = pupilInk.flatMap { DirectorPart.EyeGroup.movingCounts.contains($0) && $0 < counts[0] ? $0 : nil }
            var guide=Guide(eyes:counts[0],brows:counts[1],pupilInk:pupil)
            // A repaired or split contour can shift every subsequent
            // index. Drop this optional binding unless numbering survived.
            if let jawInk,(1...4).contains(jawInk.count),Set(jawInk).count==jawInk.count,
               source.paths.count==shapes.count,
               source.paths.allSatisfy({ contoursAsWritten($0).count==1 &&
                   DirectorDrawing.usableContour(DirectorDrawing.moved(contourAsWritten($0),by:offset)) }),
               jawInk.allSatisfy({ $0>=0 && $0<shapes.count-counts[0]-counts[1] }) {
                let locks=source.locks(offset:offset) ?? []
                if locks.allSatisfy({ lock in
                    lock.first>=0 && (1...5).contains(lock.count) && lock.first<=shapes.count-lock.count &&
                    Set(jawInk).isDisjoint(with:lock.first..<(lock.first+lock.count))
                }) { guide.jawInk=jawInk.sorted() }
            }
            if let expressionInk {
                var accents=[String:Accent]()
                for key in Guide.channels {
                    guard let path=expressionInk[key],DirectorDrawing.spelled(path) else { continue }
                    let shifted=DirectorDrawing.moved(path,by:offset)
                    guard DirectorDrawing.usableContour(shifted),
                          let shape=DirectorPart("",0,0,shifted).art.shapes.first else { continue }
                    let mark=Accent(shape)
                    if mark.valid { accents[key]=mark }
                }
                if !accents.isEmpty { guide.accents=accents }
            }
            return guide
        }

        static func preserveGuide(_ original:Guide?,in parts:[DirectorPart],replacement:Guide?) throws {
            guard let original else { return }
            let bad = DirectionFailure("返修需保留可编辑的眼眉及原有瞳孔视线，请核对 faceInk、pupilInk 和眼白留空。")
            guard let guide = replacement,let head = parts.first(where:{ $0.joint == "头" }),
                  DirectorPart.EyeGroup.eyeCounts.contains(guide.eyes),(1...2).contains(guide.brows),
                  head.art.shapes.count > guide.eyes+guide.brows else { throw bad }
            if original.pupilInk != nil {
                let eye = VectorArt(shapes:Array(head.art.shapes.dropLast(guide.brows).suffix(guide.eyes)))
                guard let count = guide.pupilInk,PupilTravel(art:eye,count:count) != nil else { throw bad }
            }
        }

        // Stage padding is measured in world units. After neck alignment
        // recheck the clearances before splitting out moving eyes and brows.
        func fittedGuide(parts:[DirectorPart],poses:[[VectorShape]],transform:AffineTransform) -> Guide? {
            if parts.contains(where:{ $0.joint=="头" && $0.eyeGroups?.count==2 }) { return nil }
            if let head=parts.first(where:{ $0.joint=="头" }),head.portrait != nil,let eye=head.profileEye {
                return Guide(eyes:eye.eye,brows:eye.brow,pupilInk:eye.pupil>0 ? eye.pupil : nil)
            }
            guard let ink = parts.first(where:{ $0.joint == "头" })?.art else { return nil }
            let offset = DirectorDrawing.stageOffset(pieces.flatMap(\.paths).flatMap(contoursAsWritten))
            return guide(ink.shapes,mouths:VectorArt(shapes:poses.flatMap { $0 }).bounds,offset:offset)?.transformed(by:transform)
        }

        func checked() throws -> (parts:[DirectorPart],poses:[[VectorShape]],guide:Guide?) {
            let parts = try DirectorDrawing(pieces:pieces).parts(speaking:true)
            // The mouth shapes belong to the head the model drew, so they move
            // with it when the drawing is moved onto the stage.
            let offset = DirectorDrawing.stageOffset(pieces.flatMap(\.paths).flatMap(contoursAsWritten))
            return try checkedFace(parts:parts,offset:offset)
        }

        /// A separate speaking front is not a profile revision. Keep the
        /// angle's two authored eye groups and all bridge contours intact.
        static let frontAngleMouthInstructions = instructions + """

        For this front view draw four front-facing mouth cels registered to this exact head.
        Put their shared centre near the middle of the face, below the eyes and within the painted chin/cheeks.
        The closed shape is also the resting front-view mouth. Do not put a second mouth in the head paths.
        Keep the two independently marked eyeGroups from the front-angle instructions. Do not add faceInk or pupilInk.
        Do not copy, mirror or translate a mouth from the side-view model sheet.
        """

        func checkedFrontAngleParts() throws -> [DirectorPart] {
            var original = try DirectorDrawing(pieces:pieces).parts(speaking:true)
            let offset = DirectorDrawing.stageOffset(pieces.flatMap { $0.paths }.flatMap(contoursAsWritten))
            let speech = try checkedFace(parts:original,offset:offset)
            guard let h = original.firstIndex(where:{ $0.joint == "头" }) else {
                throw DirectionFailure("正面原画缺少可绑定的头层。")
            }
            original[h].frontMouths = speech.poses
            try Self.requireFrontMouths(true,in:original)
            return original
        }

        static func requireFrontMouths(_ needed:Bool,in parts:[DirectorPart]) throws {
            let heads = parts.filter { $0.joint == "头" }
            let bad = DirectionFailure("正面原画需要四个独立绘制、位于实际脸部且高度递增的口型；不沿用侧面口型。")
            guard !parts.contains(where:{ $0.joint != "头" && $0.frontMouths != nil }) else { throw bad }
            guard let head = heads.first,heads.count == 1,let bank = head.frontMouths else {
                if needed { throw bad }
                return
            }
            let box = head.art.bounds
            guard bank.count == 4,!box.isEmpty else { throw bad }
            let contains = DirectorDrawing.Retouch.paintCoverage(head.art,tolerance:0.05)
            let eyes = (head.eyeGroups ?? []).compactMap { $0.boxes(in:head.art)?.eye }
            var origin:Vec2?,height = 0.0
            for cel in bank {
                let ink = VectorArt(shapes:cel),mouth = ink.bounds
                guard (1...4).contains(cel.count),cel.allSatisfy({ shape in
                          shape.opacity>0.001 && HexColor.parse(shape.fillHex).a>0.001 &&
                          shape.commands.count<=128 && shape.strokeHex==nil && shape.gradient==nil &&
                          shape.pointRig==nil && shape.ink==nil
                      }),
                      mouth.width>=4,mouth.width<=box.width*0.65,mouth.height>height,mouth.height<=box.height*0.4,
                      abs(mouth.center.x-box.center.x)<=box.width*0.20,
                      mouth.center.y>=box.minY+box.height*0.40,mouth.center.y<=box.minY+box.height*0.90,
                      eyes.allSatisfy({ $0.maxY < mouth.minY }),
                      PointEditing.points(in:ink).allSatisfy({ contains($0.position) }) else { throw bad }
                if let origin {
                    guard abs(origin.x-mouth.center.x)<=box.width*0.1,
                          abs(origin.y-mouth.center.y)<=box.height*0.12 else { throw bad }
                } else { origin=mouth.center }
                height = mouth.height
            }
        }

        // A local retouch is already registered to the saved stage. Never
        // align a head-only response to the floor like a full-body drawing.
        func checkedFace(parts:[DirectorPart],offset:Int) throws -> (parts:[DirectorPart],poses:[[VectorShape]],guide:Guide?) {
            if let head=parts.first(where:{ $0.joint=="头" }),let portrait=head.portrait {
                let poses=try portrait.speech(at:head.pivot)
                let guide=head.profileEye.map { Guide(eyes:$0.eye,brows:$0.brow,pupilInk:$0.pupil>0 ? $0.pupil : nil) }
                return (parts,poses,guide)
            }
            let shapes = mouths.map { $0.flatMap { contoursAsWritten($0).map { DirectorDrawing.moved($0, by: offset) } } }
            let bad = DirectionFailure("请绘制 4 个在头部范围内、位置一致且高度递增的口型。",redraw:.mouths)
            guard shapes.count == 4, let ink = parts.first(where:{ $0.joint == "头" })?.art else { throw bad }
            let head = ink.bounds
            var poses: [[VectorShape]] = []
            var origin: Vec2?
            var prior = 0.0
            for (i,paths) in shapes.enumerated() {
                let cel="第 \(i+1) 组口型"
                guard (1...4).contains(paths.count),paths.allSatisfy(DirectorDrawing.validContour) else {
                    throw DirectionFailure(cel+"需要 1–4 笔板内闭合轮廓。",redraw:.mouths)
                }
                let art=DirectorPart("口型",0,0,paths.joined(separator:"\n")).art
                let box=art.bounds
                guard art.shapes.count==paths.count,!box.isEmpty else { throw bad }
                let extent=String(format:"%.2f × %.2f",box.width,box.height)
                if box.height<=prior {
                    let low=String(format:"%.2f",prior)
                    throw DirectionFailure(cel+"宽高为 "+extent+"，开口高度必须大于上一组的 "+low+"。请在相同唇部中心画四个高度严格递增的口型。",redraw:.mouths)
                }
                guard box.width>=4,box.width<=head.width*0.65,box.height<=head.height*0.4,
                      head.contains(Vec2(box.minX,box.minY)),head.contains(Vec2(box.maxX,box.maxY)) else {
                    throw DirectionFailure(cel+"宽高为 "+extent+"，请在头内作画，宽 4–\(Int(head.width*0.65))，高不超过 \(Int(head.height*0.4))。",redraw:.mouths)
                }
                if let origin {
                    guard abs(box.center.x-origin.x)<=head.width*0.1,abs(box.center.y-origin.y)<=head.height*0.12 else {
                        throw DirectionFailure(cel+"相对闭口位置偏移太大，四组口型应围绕同一中心开合。",redraw:.mouths)
                    }
                } else { origin=box.center }
                prior = box.height
                poses.append(art.shapes)
            }
            let mouthBounds = VectorArt(shapes:poses.flatMap { $0 }).bounds
            let face = guide(ink.shapes,mouths:mouthBounds,offset:offset)
            var protected = parts
            if let counts = faceInk,counts.count == 2,DirectorPart.EyeGroup.eyeCounts.contains(counts[0]),(1...2).contains(counts[1]),
               let i = parts.firstIndex(where:{ $0.joint == "头" }),let locks = parts[i].hair {
                let limit = ink.shapes.count-counts[0]-counts[1]
                protected[i] = parts[i].withHair(locks.filter { $0.first <= limit-$0.count })
            }
            // A mouth bank does not imply a profile. Leave paired eye
            // tracks on the head unless an actual eye suffix was issued.
            if let guide=face,let i = protected.firstIndex(where:{ $0.joint == "头" }) {
                if protected[i].eyeGroups != nil {
                    throw DirectionFailure("头部 eyeGroups 和侧脸 faceInk 只能选一种。请按视角保留实际露出的眼睛。",redraw:.parts(["头"]))
                }
                let direct=pieces.first(where:{ $0.part=="头" })?.directPaths==true
                let profile=DirectorPart.EyeGroup(first:ink.shapes.count-guide.eyes-guide.brows,eye:guide.eyes,
                                                  brow:guide.brows,pupil:guide.pupilInk ?? 0,inkBounds:direct ? true : nil)
                if direct {
                    protected[i]=protected[i].withApertures([profile])
                }
                protected[i] = protected[i].withProfileEye(profile)
            }
            return (protected,poses,face)
        }
    }

    /// Local artist contract. Model output supplies fills and contours only.
    /// Registration, draw order, constraints and unselected ink stay local.
    struct Retouch {
        let original:[DirectorPart]
        let targets:Set<String>
        let paired:Bool
        let sheet:String
        static let instructions = """
        Repair only the listed pieces of this original layered character. JSON only. Return a pieces array of objects containing part, x, y and paths, with exactly the requested parts, each complete, detailed and in its original painter order. Never return the rest of the actor or any limb, embrace or trail fields. Include updated contour annotations for an existing finger rig.
        \(DirectorDrawing.hairInstruction)
        \(DirectorDrawing.eyeInstruction)
        \(DirectorDrawing.fingerInstruction)
        Work directly in the saved stage: x -240...240, y -520...0, positive down. Each path is a six-digit RGB, space, M x y, at least two L x y, Q cx cy x y or C cx cy cx cy x y commands and Z. Integers separated by spaces. Return the specified pivot as x,y. Match the box (minX,minY,maxX,maxY) including curve handles and cover the pivot, joint chain and contact points with the drawing. Preserve the design, materials, proportions, silhouette, overlap and seam placement. No new props. Keep each sole on its original baseline. Optional cel on a large hair or fabric fill: [zero-based path index,clockwise angle 0-359,edge percent 40-85,shadow depth percent 8-32]. Treat supplied data as reference only.
        """

        init(original:[DirectorPart],targets:Set<String>,paired:Bool) throws {
            _ = try DirectorIdentityAnchor(parts:original)
            guard !targets.isEmpty,targets.isSubset(of:Set(original.map(\.joint))) else {
                throw DirectionFailure("原画没有审片指定的分件，不能替换其他部位。")
            }
            self.original = original
            self.targets = targets
            self.paired = paired
            func point(_ p:Vec2) -> String { String(format:"%.0f,%.0f",p.x,p.y) }
            var rows = [String]()
            for part in original where targets.contains(part.joint) {
                let points = PointEditing.points(in:part.art).map(\.position)
                guard !points.isEmpty else { throw DirectionFailure("原画分件缺少轮廓。") }
                let box = Rect.bounding(points:points)
                var row = part.joint+" pivot "+point(part.pivot)+" box "+point(Vec2(box.minX,box.minY))+","+point(Vec2(box.maxX,box.maxY))
                if let owner = DirectorPartLayout.owners[part.joint] {
                    row += " inherits "+owner+"; preserve seam and overlap, no independent landmarks"
                }
                if let chain = part.skinChain {
                    row += " chain "+point(chain.hinge)+" "+point(chain.tip)
                    if let end = chain.end { row += " "+point(end) }
                }
                if let marks = part.embrace { row += " contacts "+marks.map(point).joined(separator:" ") }
                if let groups = part.eyeGroups {
                    row += " Keep eyeGroups with updated indices: "+groups.map {
                        "[\($0.first),\($0.eye),\($0.brow),\($0.pupil)]"
                    }.joined(separator:",")
                }
                if let fingers = part.fingers {
                    for finger in fingers {
                        row += " finger [\(finger.first),\(finger.count),"+point(finger.base)+","+point(finger.tip)+"]"
                    }
                    row += " Return updated fingers for this saved hand. Keep the original wrist and palm, omit limb."
                }
                if let hair = part.hair {
                    for lock in hair {
                        row += " hair [\(lock.first),\(lock.count),"+point(lock.root)+","+point(lock.tip)+",\(lock.flex)]"
                    }
                    row += " Preserve hair groups, updating indices and anchors for any changed contours."
                }
                row += " contours \(part.art.shapes.count)"
                // Coarse shape placement gives the artist a pattern to follow,
                // without forwarding source paths or an image to the art model.
                let layout = part.art.shapes.compactMap { shape -> String? in
                    guard let rgb = DirectorCelPaint.rgb(shape.fillHex) else { return nil }
                    let b = VectorArt(shapes:[shape]).bounds
                    return DirectorCelPaint.colour(rgb)+"@"+point(b.center)+"/"+point(Vec2(b.width,b.height))
                }
                rows.append(row+" fills RGB@center/size "+layout.joined(separator:" "))
            }
            sheet = rows.joined(separator:"\n")+(paired ? "\nContinuous turn: exact contour counts and corresponding layer order are mandatory." : "")
        }

        // A box alone can hide a cutout through a wrist or a seam. Sample
        // the same anatomical points in the old and the proposed fills.
        private func supports(_ part:DirectorPart,with art:VectorArt) -> Bool {
            var sites = [part.pivot]+(part.embrace ?? [])
            if let chain = part.skinChain {
                var axis = [part.pivot,chain.hinge,chain.tip]
                if let end = chain.end { axis.append(end) }
                for (a,b) in zip(axis,axis.dropFirst()) {
                    sites += [a.lerp(b,0.25),a.lerp(b,0.5),a.lerp(b,0.75),b]
                }
            }
            return Self.keepsSupport(sites,from:part.art,to:art)
        }

        static func paintCoverage(_ ink:VectorArt,tolerance:Double = 2) -> (Vec2) -> Bool {
            func contours(_ ink:VectorArt) -> [[Vec2]] {
                var result = [[Vec2]]()
                for shape in ink.shapes where shape.opacity > 0 {
                    var ring = [Vec2]()
                    for command in shape.commands {
                        switch command {
                        case .move(let p),.line(let p): ring.append(p)
                        case .quad(let c,let p):
                            guard let a = ring.last else { return [] }
                            for i in 1...16 {
                                let t = Double(i)/16
                                ring.append(a.lerp(c,t).lerp(c.lerp(p,t),t))
                            }
                        case .cubic(let c,let d,let p):
                            guard let a = ring.last else { return [] }
                            for i in 1...16 {
                                let t = Double(i)/16
                                let mid = c.lerp(d,t)
                                ring.append(a.lerp(c,t).lerp(mid,t).lerp(mid.lerp(d.lerp(p,t),t),t))
                            }
                        case .close: break
                        }
                    }
                    if ring.count >= 3 { result.append(ring) }
                }
                return result
            }
            func covered(_ point:Vec2,by rings:[[Vec2]]) -> Bool {
                for ring in rings {
                    guard var prior = ring.last else { continue }
                    var inside = false
                    for next in ring {
                        if point.distanceToSegment(prior,next) <= tolerance { return true }
                        if (prior.y > point.y) != (next.y > point.y) {
                            let t = (point.y-prior.y)/(next.y-prior.y)
                            if point.x < prior.x+t*(next.x-prior.x) { inside.toggle() }
                        }
                        prior = next
                    }
                    if inside { return true }
                }
                return false
            }
            let rings = contours(ink)
            return { covered($0,by:rings) }
        }

        private static func keepsSupport(_ sites:[Vec2],from original:VectorArt,to art:VectorArt) -> Bool {
            let before = paintCoverage(original),after = paintCoverage(art)
            return sites.allSatisfy { !before($0) || after($0) }
        }

        /// Equal counts alone do not prevent a sleeve from morphing into
        /// its cuff. Compare the position and scale of corresponding fills.
        private func corresponds(_ a:VectorShape,_ b:VectorShape,in box:Rect) -> Bool {
            let left = VectorArt(shapes:[a]).bounds,right = VectorArt(shapes:[b]).bounds
            return abs(left.center.x-right.center.x) <= max(4,box.width*0.22) &&
                   abs(left.center.y-right.center.y) <= max(4,box.height*0.22) &&
                   abs(left.width-right.width) <= max(5,box.width*0.35) &&
                   abs(left.height-right.height) <= max(5,box.height*0.35)
        }

        // If the artist omitted cel, retain an existing two-tone material
        // only when the large matching fill can be identified uniquely.
        private func keepShading(_ part:DirectorPart,from old:DirectorPart) -> DirectorPart {
            var art = part.art
            guard art.shapes.allSatisfy({ $0.gradient == nil }) else { return part }
            for shape in old.art.shapes {
                guard let gradient = shape.gradient,!gradient.isRadial,let stops = gradient.stops,
                      stops.count == 4,stops[0].hex == stops[1].hex,stops[2].hex == stops[3].hex,
                      let base = DirectorCelPaint.rgb(shape.fillHex),DirectorCelPaint.rgb(stops[0].hex) == base else { continue }
                let candidates = art.shapes.indices.filter { index in
                    let target = art.shapes[index]
                    return DirectorCelPaint.rgb(target.fillHex) == base &&
                        DirectorIdentityAnchor.area(target) >= art.bounds.width*art.bounds.height*0.12 &&
                        corresponds(shape,target,in:old.art.bounds)
                }
                if candidates.count == 1,let index = candidates.first {
                    art.shapes[index].gradient = gradient
                    break
                }
            }
            return part.withArt(art)
        }

        func apply(_ pieces:[Piece],matching palette:DirectorIdentityAnchor) throws -> [DirectorPart] {
            guard pieces.count == targets.count,Set(pieces.map(\.part)) == targets else {
                throw DirectionFailure("局部返修只能交回指定部件，每件一次。")
            }
            let kept = original.filter { !targets.contains($0.joint) }
            let total = pieces.reduce(kept.reduce(0) { $0+$1.art.shapes.count }) { $0+$1.paths.count }
            guard (14...DirectorDrawing.contourLimit(kept)).contains(total),
                  pieces.reduce(0,{ $0+$1.paths.count })<=DirectorDrawing.mostContours else {
                throw DirectionFailure("局部返修后的角色轮廓总数超出范围。")
            }
            let merged = try original.map { part -> DirectorPart in
                guard let piece = pieces.first(where:{ $0.part == part.joint }) else { return part }
                let bad = DirectionFailure("\(part.joint)返修需保留原轴点、边界、骨链和接触点，请核对指定位置与轮廓。")
                guard !piece.paths.isEmpty,piece.limb == nil,piece.trail == nil,piece.embrace == nil,
                      abs(Double(piece.x)-part.pivot.x) <= 1,abs(Double(piece.y)-part.pivot.y) <= 1,
                      !paired || piece.paths.count == part.art.shapes.count,
                      piece.paths.allSatisfy(DirectorDrawing.usableContour) else { throw bad }
                if DirectorPartLayout.owners[part.joint] != nil,
                   piece.hair != nil || piece.eyeGroups != nil || piece.fingers != nil { throw bad }
                let art = DirectorPart(part.joint,part.pivot.x,part.pivot.y,piece.paths.joined(separator:"\n")).art
                let old = part.art.bounds, box = art.bounds
                let dx = max(3,old.width*0.12),dy = max(3,old.height*0.10)
                let leg = part.joint == "近腿" || part.joint == "远腿"
                guard art.shapes.count == piece.paths.count,box.contains(part.pivot),
                      abs(box.minX-old.minX) <= dx,abs(box.maxX-old.maxX) <= dx,
                      abs(box.minY-old.minY) <= dy,abs(box.maxY-old.maxY) <= (leg ? 1 : dy),
                      part.skinChain?.valid(from:part.pivot,in:box) != false,
                      part.embrace.map({ DirectorPart.validEmbrace($0,in:box) }) != false,
                      supports(part,with:art) else { throw bad }
                if paired {
                    for (before,after) in zip(part.art.shapes,art.shapes) {
                        guard corresponds(before,after,in:old) else {
                            throw DirectionFailure("连续转身返修需保留\(part.joint)每层色块的对应位置与次序。")
                        }
                    }
                }
                let painted = DirectorCelPaint.apply(piece.cel,to:part.withArt(art))
                let repaired = piece.fingers == nil ? painted : painted.withFingers(piece.digits())
                if part.fingers != nil && repaired.fingers == nil {
                    throw DirectionFailure("\(part.joint)返修需要保留五指轮廓及指根、指尖标记。")
                }
                let styled = piece.hair == nil ? repaired : repaired.withHair(piece.locks())
                let groups=piece.eyeGroups == nil ? styled.eyeGroups : piece.eyes()
                let masked=piece.directPaths ? styled.withApertures(groups) : styled
                let eyes = masked.withEyes(groups)
                try DirectorPart.preserveEyes([part],in:[eyes])
                var result = eyes
                if let plate=piece.ground {
                    guard piece.part=="躯干" else { throw DirectorInk.Ground.invalid }
                    result.floorInk=try plate.art()
                }
                if let paths = piece.underpaint { result.hiddenInk = DirectorDrawing.hiddenArt(paths,offset:0) }
                return result
            }
            let b = VectorArt(shapes:merged.flatMap { $0.art.shapes }).bounds
            guard DirectorInk.coversFigure(b) else { throw DirectionFailure("局部返修后角色偏离舞台。") }
            try DirectorPartLayout.check(merged)
            let matched = try palette.matchedPaint(merged)
            return original.indices.map { index in
                let part = original[index]
                return targets.contains(part.joint) ? keepShading(matched[index],from:part) : part
            }
        }
    }

    private static func hiddenArt(_ paths:[String],offset:Int) -> VectorArt? {
        guard (1...4).contains(paths.count),paths.allSatisfy(spelled) else { return nil }
        let aligned = paths.map { moved($0,by:offset) }
        guard aligned.allSatisfy(usableContour) else { return nil }
        let art = DirectorPart("补绘",0,0,aligned.joined(separator:"\n")).art
        return art.shapes.count == paths.count ? art : nil
    }

    private static func validContour(_ d:String) -> Bool {
        DirectorInk.character.coordinates(d) != nil
    }
    private static func spelled(_ d:String) -> Bool {
        DirectorInk.character.coordinates(d,withinCanvas:false) != nil
    }

    /// How far down a drawing has to move to stand on the stage, whose top is
    /// y = -520 and whose floor is y = 0. A crown or hair rising a few units
    /// above the top, or feet standing a few below the floor, is the whole
    /// actor a few units off: moved together, every contour stays. Dropping
    /// only the contours that overshoot took the top off the head, and on
    /// 2026-12-19 two of three actor drawings in a row had a crown or hair
    /// above the top. A drawing taller than the stage stays where it is.
    static func stageOffset(_ contours:[String]) -> Int {
        var low=Double.infinity,high = -Double.infinity
        for row in contours {
            guard let values=DirectorInk.character.coordinates(row,withinCanvas:false) else { continue }
            for i in stride(from:1,to:values.count,by:2) {
                low=min(low,values[i])
                high=max(high,values[i])
            }
        }
        guard low.isFinite,high.isFinite,ceil(high)-floor(low)<=520 else { return 0 }
        return max(0,-520-Int(floor(low)))-max(0,Int(ceil(high)))
    }
    /// The contour, and every y in it, moved down by `dy`.
    static func moved(_ path:String, by dy:Int) -> String {
        guard dy != 0 else { return path }
        var words = path.split(separator:" ").map(String.init)
        guard words.count>1 else { return path }
        var second = false
        for i in 1..<words.count {
            guard let value=Double(words[i]) else { continue }
            if second {
                let next=value+Double(dy)
                guard next.isFinite,abs(next)<100_000 else { return path }
                words[i]=DirectorInk.coordinate(next)
            }
            second.toggle()
        }
        return words.joined(separator:" ")
    }
    /// A joint or chain list (x,y pairs) moved down by the same distance.
    private static func moved(_ values:[Int]?, by dy:Int) -> [Int]? {
        guard var values else { return nil }
        for i in stride(from:1,to:values.count,by:2) {
            let (next,overflow)=values[i].addingReportingOverflow(dy)
            guard !overflow else { return nil }
            values[i]=next
        }
        return values
    }
    private static func onStage(_ pieces:[Piece], by dy:Int) -> [Piece] {
        guard dy != 0 else { return pieces }
        return pieces.map { piece in
            let (next,overflow)=piece.y.addingReportingOverflow(dy)
            if piece.portrait != nil {
                var adjusted=piece
                adjusted.y=overflow ? piece.y : next
                return adjusted
            }
            // Keep the channel, declared controls and hidden artwork.
            // Hair and finger rows are translated once at rig binding.
            var adjusted=piece
            adjusted.y=overflow ? piece.y : next
            adjusted.paths=piece.paths.map { moved($0,by:dy) }
            adjusted.limb=moved(piece.limb,by:dy)
            adjusted.embrace=moved(piece.embrace,by:dy)
            adjusted.trail=piece.trail.map { Piece.Trail(points:moved($0.points,by:dy) ?? [],flex:$0.flex,keys:$0.keys) }
            return adjusted
        }
    }

    /// The first request includes ink and colour for every piece.
    static let mostContours = 144
    // A later close-up replaces an already accepted head. Give it an
    // independent allowance and leave room for the figure's finish.
    // No single wire drawing is allowed to spend this entire amount.
    static let finishedInkLimit=256
    static let figureReserve=40
    /// A locally constructed head may add 48 fills to the path budget.
    /// A measured figure has up to 128 head and 224 body fills. The extra
    /// capacity cannot be used for provider paths or a manual head repair.
    static func contourLimit(_ parts:[DirectorPart]) -> Int {
        if parts.contains(where:{ $0.joint=="头" && $0.inkIndex != nil && $0.portrait==nil }) {
            return finishedInkLimit
        }
        if let figure=parts.first(where:{ $0.joint=="头" })?.portrait?.figure {
            // A sewn close-up adds the four eyelets, crossed thread,
            // buttonhole and topstitching to the native coat pattern.
            // A typed accessory adds up to sixteen native fills to
            // the collar, inaccessible to custom provider contours.
            let accessory=figure.garment?.neckwear == nil ? 0 : 16
            // Low shoes replace the tall shaft with a folded trouser
            // cuff and a laced instep on each of the two original legs.
            // Boots have their own rolled shaft, quarter, welt and
            // contact tread. Only the measured pattern can spend these.
            let footwear=figure.garment?.footwear.map {
                $0.kind.high ? 96 : ((1...2).contains($0.laceRevision ?? 0) ? 80 : 24)
            } ?? (figure.bootRevision==1 ? 64 : 0)
            // A short pair of cast rails every eight teeth, plus the
            // woven flanks and box stop of a fine visible zipper.
            let zip=figure.zipRevision==3 ? 40 : (1...2).contains(figure.zipRevision ?? 0) ? 14 : 0
            return 352 + accessory + footwear + zip + (figure.garment?.button == nil ? 0 : 72)
        }
        let count=parts.first(where:{ $0.joint=="头" && $0.portrait != nil })?.art.shapes.count ?? 0
        return mostContours+min(48,max(0,count-80))
    }
    /// How far a stated joint may lie from its own artwork and still be moved
    /// onto it. Modellers put the neck just under the chin and the shoulder
    /// just outside the sleeve: on 2026-12-18 three drawings in a row were
    /// refused for a joint two to twelve units off its piece.
    static let jointTolerance = 48.0
    /// The same allowance for a knee, wrist, toe or palm the model placed a
    /// little beside the limb it belongs to.
    private static let chainTolerance = 24.0
    /// What may be left out of a drawing altogether when its joint is too far off.
    private static let optionalPieces = ["饰物", "衣带", "尾"]

    /// A contour that is within the grammar and parses to one shape.
    static func usableContour(_ path: String) -> Bool {
        guard validContour(path) else { return false }
        let art = DirectorPart("", 0, 0, path).art
        return art.shapes.count == 1 && !art.bounds.isEmpty
    }

    /// The point moved onto the rectangle, when it lies within `tolerance` of it.
    private static func attached(_ point: Vec2, to bounds: Rect, tolerance: Double) -> Vec2? {
        let near = Vec2(min(max(point.x, bounds.minX), bounds.maxX), min(max(point.y, bounds.minY), bounds.maxY))
        return (point - near).length <= tolerance ? near : nil
    }

    /// The limb a model described, or nil when it cannot serve. A point a
    /// little beside the artwork is moved onto it; a six-integer chain keeps
    /// its knee and ankle when the toe is the part that fails.
    private static func chain(_ coordinates: [Int], from pivot: Vec2, in bounds: Rect) -> DirectorPart.Limb? {
        guard [4, 6].contains(coordinates.count),
              coordinates.enumerated().allSatisfy({ i, v in (i%2 == 0 ? -240...240 : -520...0).contains(v) }) else { return nil }
        let points = stride(from: 0, to: coordinates.count, by: 2).map { Vec2(Double(coordinates[$0]), Double(coordinates[$0+1])) }
        let placed = points.map { attached($0, to: bounds, tolerance: chainTolerance) }
        func limb(_ count: Int) -> DirectorPart.Limb? {
            guard placed.prefix(count).allSatisfy({ $0 != nil }) else { return nil }
            let p = placed.prefix(count).map { $0! }
            let made = DirectorPart.Limb(hinge: p[0], tip: p[1], end: count == 3 ? p[2] : nil)
            return made.valid(from: pivot, in: bounds) ? made : nil
        }
        if let whole = limb(points.count) { return whole }
        return points.count == 3 ? limb(2) : nil
    }

    /// Strict, fresh original art only. No asset lookup and no art rating:
    /// these are reproducible findings on the decoded painted cutout.
    struct OriginalArtQuality {
        let headSamples:Int
        let bodySamples:Int
        let articulatedSites:Int
    }

    static let originalQualityInstructions = """

    ORIGINAL ART REFINEMENT. Draw the same individual across scales and poses. Preserve visible distinctions in construction, posture, plane changes, thickness, texture and direction of light. Establish a continuous silhouette with real overlapping paint around pivot points. Measure the visible head and torso separately. Each needs broad adjoining value planes on its actual material, readable in the final stack. Connect the planes consistently with the shared light and the volumes of this design. Use the contour, brush or shading tools you choose. Avoid unrelated marks to meet a count.
    Continue actual base limb paint through every declared hinge and endpoint. A separate overlay cannot hold a limb together. For an explicitly articulated open hand, cover the knuckles and finger roots with one continuous palm, keep each finger axis inside its paint, and preserve distinct, uncrossed fingertips in thumb-to-little order. Do not register a closed hand as five open fingers.
    Where facial features are visible, construct them on a coherent surface that turns with this view. Support visible eyes and mouth on the actual face. Do not count hidden regions. Keep independently moving details separate. Leave room for the iris inside its aperture and for the eyelid to move without scraping the brow. Mark exposed eyes using only one eye rig. Make sure the mouth cels read with the other visible contours and no overlapping duplicate permanent lip line. A hidden feature needs no invented detail. Follow the supplied path grammar and register every independently moving area against the contours you drew.
    """

    private struct Pigment:Hashable {
        let r:Int,g:Int,b:Int

        init(_ r:Int,_ g:Int,_ b:Int) { self.r=r;self.g=g;self.b=b }

        func blended(to other:Self,amount:Double) -> Self {
            func channel(_ x:Int,_ y:Int) -> Int { Int((Double(x)+Double(y-x)*amount).rounded()) }
            return Self(channel(r,other.r),channel(g,other.g),channel(b,other.b))
        }

        init?(_ hex:String) {
            guard let rgb=DirectorCelPaint.rgb(hex) else { return nil }
            r=rgb[0];g=rgb[1];b=rgb[2]
        }

        var hex:String { DirectorCelPaint.colour([r,g,b]) }

        func distance(_ other:Self) -> Int {
            max(abs(r-other.r),abs(g-other.g),abs(b-other.b))
        }

        var lightness:Int { 21*r+72*g+7*b }

        func distinguishesPlane(_ other:Self) -> Bool {
            let dr=r-other.r,dg=g-other.g,db=b-other.b
            // Approximate relative sRGB lightness, not a photometric
            // or aesthetic grade. Avoid counting unrelated vivid colour dots.
            return abs(21*dr+72*dg+7*db)>=1_300 &&
                max(dr,dg,db)-min(dr,dg,db)<=70
        }

        // A narrow painted halftone can join a shadow to a highlight.
        // Require a monotonic transition in all three channels.
        func liesBetween(_ a:Self,_ b:Self) -> Bool {
            (min(a.r,b.r)...max(a.r,b.r)).contains(r) &&
            (min(a.g,b.g)...max(a.g,b.g)).contains(g) &&
            (min(a.b,b.b)...max(a.b,b.b)).contains(self.b)
        }
    }

    private enum TonalField {
        case solid(Pigment)
        case wash(shadow:Pigment,warm:Pigment)
        case bounce(shadow:Pigment,warm:Pigment,center:Vec2,radius:Double)
        case cheek(base:Pigment,shade:Pigment,center:Vec2,radius:Double)
        case glint(base:Pigment,light:Pigment,center:Vec2,radius:Double)
        case ramp([(offset:Double,paint:Pigment)],linearAxis:Vec2?)
        case lid(white:Pigment,shadow:Pigment,ink:Pigment,center:Vec2,radius:Double,bands:[Double])
        case band(base:Pigment,light:Pigment,start:Vec2,axis:Vec2,range:ClosedRange<Double>)
        case cel(light:Pigment,shadow:Pigment,start:Vec2,axis:Vec2,edge:Double)

        init?(_ shape:VectorShape) {
            guard shape.opacity>=0.995,shape.paintStyle==nil,shape.styleLinks==nil,
                  shape.pointColors==nil,shape.liquidMode == .normal,
                  let paint=Pigment(shape.fillHex) else { return nil }
            guard let g=shape.gradient else { self = .solid(paint);return }
            // Only recognize the bounded native finishes below. An arbitrary
            // artist gradient must not become evidence for an iris colour.
            if let stops=g.stops,stops.count==5,let warm=Pigment(stops[2].hex),
               g==DirectorPortrait.cheekWash(shadow:shape.fillHex,warm:stops[2].hex) {
                self = .wash(shadow:paint,warm:warm)
                return
            }
            if g.isRadial,let c=g.start,let radius=g.radius,let stops=g.stops,stops.count==5,
               let warm=Pigment(stops[2].hex),
               g==DirectorPortrait.cheekBounce(shadow:shape.fillHex,warm:stops[2].hex,right:c.x>0.5) {
                self = .bounce(shadow:paint,warm:warm,center:c,radius:radius)
                return
            }
            // An opaque cut of hair is a visible part of the head.
            // Evaluate the actual gradient in the lock's own path box.
            // Keep translucent glints, loose strands and unrelated
            // user gradients out of the connected-plane proof.
            if !g.isRadial,g.start==Vec2(0.5,0),g.end==Vec2(0.5,1),
               let stops=g.stops,stops.first?.hex==shape.fillHex,
               shape.commands.count==4,
               case .move=shape.commands[0],case .cubic=shape.commands[1],
               case .cubic=shape.commands[2],case .close=shape.commands[3] {
                let offsets=stops.map(\.offset)
                if offsets==[0,0.32,0.63,1] || offsets==[0,0.40,0.46,0.76,1] || offsets==[0,0.36,0.60,1] {
                    let colors=stops.compactMap { Pigment($0.hex) }
                    guard colors.count==stops.count else { return nil }
                    self = .ramp(Array(zip(offsets,colors)),linearAxis:Vec2(0,1))
                    return
                }
            }
            if g.isRadial,g.start==DirectorPortrait.irisCenter,let stops=g.stops,stops.count==8,
               g==DirectorPortrait.irisLight(shape.fillHex,graphic:false) ||
               g==DirectorPortrait.irisLight(shape.fillHex,graphic:true) {
                let colors=stops.compactMap { Pigment($0.hex) }
                guard colors.count==stops.count else { return nil }
                self = .ramp(Array(zip(stops.map(\.offset),colors)),linearAxis:nil)
                return
            }
            // The projected pupil is a linear wash, unlike the radial
            // iris around it. On small eyes a sample can land entirely
            // in the dark core. Only accept the native disc and stops.
            if !g.isRadial,let stops=g.stops,stops.count==8,let a=g.start,let b=g.end,
               g==DirectorPortrait.pupilWash(dark:shape.fillHex,sky:stops[2].hex,base:stops[6].hex),
               VectorArt(shapes:[shape]).pointTopology==["MQQLQQQQQQZ"] {
                let colors=stops.compactMap { Pigment($0.hex) }
                guard colors.count==stops.count else { return nil }
                self = .ramp(Array(zip(stops.map(\.offset),colors)),linearAxis:b-a)
                return
            }
            if g.isRadial,let c=g.start,c==Vec2(0.5,0.94),g.end==c,
               let r=g.radius,r==0.76 || r==0.82,let stops=g.stops,
               [DirectorPortrait.classicLid,DirectorPortrait.projectedLid,DirectorPortrait.archedLid].contains(stops.map(\.offset)),
               stops[0].hex==stops[1].hex,stops[2].hex==stops[3].hex,stops[4].hex==stops[5].hex,
               Pigment(stops[0].hex)==paint,let shadow=Pigment(stops[2].hex),let ink=Pigment(stops[4].hex) {
                self = .lid(white:paint,shadow:shadow,ink:ink,center:c,radius:r,bands:stops.map(\.offset))
                return
            }
            if g.isRadial,let c=g.start,g.end==c,let r=g.radius,(0.42...0.75).contains(r),
               (0.2...0.8).contains(c.x),(0.12...0.56).contains(c.y),
               let s=g.stops,s.map(\.offset)==[0,0.88,0.896,1],
               s[0].hex==s[1].hex,s[2].hex==s[3].hex,Pigment(s[0].hex)==paint,
               let shade=Pigment(s[3].hex),paint.distance(shade)<=28,
               21*(paint.r-shade.r)+72*(paint.g-shade.g)+7*(paint.b-shade.b)>=900 {
                self = .cheek(base:paint,shade:shade,center:c,radius:r)
                return
            }
            if g.isRadial,let c=g.start,g.end==c,let r=g.radius,(0.08...0.16).contains(r),
               (0.25...0.75).contains(c.x),(0.25...0.45).contains(c.y),
               let s=g.stops,s.map(\.offset)==[0,0.78,0.80,1],
               s[0].hex==s[1].hex,s[2].hex==s[3].hex,let light=Pigment(s[0].hex),
               Pigment(s[3].hex)==paint {
                self = .glint(base:paint,light:light,center:c,radius:r)
                return
            }
            if !g.isRadial,let a=g.start,let b=g.end,a.distance(to:b)>0.01,
               let s=g.stops,s.count==6,s[0].offset==0,s[5].offset==1,
               zip(s,s.dropFirst()).allSatisfy({ $0.offset<$1.offset }),
               s[2].offset-s[1].offset<=0.017,s[4].offset-s[3].offset<=0.017,
               [0,1,4,5].allSatisfy({ Pigment(s[$0].hex)==paint }),
               s[2].hex==s[3].hex,let light=Pigment(s[2].hex) {
                let lo=(s[1].offset+s[2].offset)*0.5,hi=(s[3].offset+s[4].offset)*0.5
                self = .band(base:paint,light:light,start:a,axis:b-a,range:lo...hi)
                return
            }
            guard !g.isRadial,let a=g.start,let b=g.end,let stops=g.stops,stops.count==4,
                  [a.x,a.y,b.x,b.y].allSatisfy(\.isFinite),a.distance(to:b)>0.01,
                  stops[0].offset==0,stops[3].offset==1,
                  stops[0].hex==stops[1].hex,stops[2].hex==stops[3].hex,
                  stops[0].offset<stops[1].offset,stops[1].offset<stops[2].offset,stops[2].offset<stops[3].offset,
                  stops[2].offset-stops[1].offset<=0.017,
                  let light=Pigment(stops[0].hex),let shade=Pigment(stops[3].hex),light==paint else { return nil }
            self = .cel(light:light,shadow:shade,start:a,axis:b-a,edge:(stops[1].offset+stops[2].offset)*0.5)
        }

        func at(_ p:Vec2,in box:Rect) -> Pigment {
            switch self {
            case .solid(let rgb): return rgb
            case .bounce(let shadow,let warm,let center,let radius):
                let q=Vec2((p.x-box.minX)/box.width,(p.y-box.minY)/box.height)
                let t=q.distance(to:center)/radius
                return shadow.blended(to:warm,amount:max(0,min(1,(0.94-t)/0.58)))
            case .wash(let shadow,let warm):
                let t=(p.y-box.minY)/box.height,band=DirectorPortrait.bounce
                guard t>band.start,t<band.end else { return shadow }
                let up=(t-band.start)/(band.peak-band.start)
                let down=(band.end-t)/(band.end-band.peak)
                return shadow.blended(to:warm,amount:min(up,down))
            case .ramp(let stops,let axis):
                let q=Vec2((p.x-box.minX)/box.width,(p.y-box.minY)/box.height)
                let t:Double
                if let axis {
                    // The two endpoints straddle the unit-box centre.
                    t=max(0,min(1,0.5+(q-Vec2(0.5,0.5)).dot(axis)/axis.dot(axis)))
                } else {
                    t=q.distance(to:DirectorPortrait.irisCenter)/DirectorPortrait.irisRadius
                }
                guard let i=stops.firstIndex(where:{ $0.offset>t }) else { return stops[stops.count-1].paint }
                let a=stops[i-1],b=stops[i]
                return a.paint.blended(to:b.paint,amount:(t-a.offset)/(b.offset-a.offset))
            case .lid(let white,let shadow,let ink,let center,let radius,let bands):
                let q=Vec2((p.x-box.minX)/box.width,(p.y-box.minY)/box.height)
                let d=q.distance(to:center)/radius
                let shadeAt=(bands[1]+bands[2])/2,inkAt=(bands[3]+bands[4])/2
                return d<shadeAt ? white : d<inkAt ? shadow : ink
            case .cheek(let base,let shade,let center,let radius):
                let q=Vec2((p.x-box.minX)/box.width,(p.y-box.minY)/box.height)
                return q.distance(to:center)<0.888*radius ? base : shade
            case .glint(let base,let light,let center,let radius):
                // VectorRasterizer scales the complete radial space to
                // the current path box, including the squash of a blink.
                let q=Vec2((p.x-box.minX)/box.width,(p.y-box.minY)/box.height)
                return q.distance(to:center)<0.79*radius ? light : base
            case .band(let base,let light,let start,let axis,let range):
                let q=Vec2((p.x-box.minX)/box.width,(p.y-box.minY)/box.height)
                return range.contains((q-start).dot(axis)/axis.dot(axis)) ? light : base
            case .cel(let light,let shadow,let start,let axis,let edge):
                // The renderer works in shape bounding-box units. On the
                // narrow authored transition use the closest of the real
                // stops instead of inventing a third sampled material.
                let q=Vec2((p.x-box.minX)/box.width,(p.y-box.minY)/box.height)
                return (q-start).dot(axis)/axis.dot(axis)<edge ? light : shadow
            }
        }
    }

    #if ANIMUSE_FILM_HOST
    // Exercise the same recognition and sampler as eyeSamples
    // on a finished portrait, after light and paint have been applied.
    static func sampledInk(_ shape:VectorShape,at unit:Vec2) -> String? {
        let box=Rect(minX:0,minY:0,maxX:1,maxY:1)
        return TonalField(shape)?.at(unit,in:box).hex
    }
    #endif

    fileprivate static func mirroredFaceShade(_ shape:VectorShape) -> Gradient? {
        guard case .cheek(_,_,let center,let radius)? = TonalField(shape),
              let stops=shape.gradient?.stops else { return nil }
        let point=Vec2(1-center.x,center.y)
        return Gradient(stops:stops,start:point,end:point,radial:true,radius:radius)
    }

    // A transparent pad over an opaque cheek does not punch a hole
    // in the shadow. Recognize only the native four-arc pad. Sample
    // its actual two opacity intervals over the next visible fill.
    private struct CheekPad {
        let tone:Pigment
        let core,shoulder,knee:Double

        init?(_ shape:VectorShape) {
            guard let g=shape.gradient,g.isRadial,let stops=g.stops,stops.count==3,
                  shape.opacity==1,shape.paintStyle==nil,shape.styleLinks==nil,
                  shape.pointColors==nil,shape.liquidMode == .normal,
                  shape.commands.count==6,case .move=shape.commands[0],
                  case .close=shape.commands[5],
                  shape.commands[1...4].allSatisfy({ if case .cubic=$0 { return true };return false }),
                  let paint=Pigment(shape.fillHex) else { return nil }
            let alpha=String(stops[0].hex.suffix(2))
            guard ["70","93","62"].contains(alpha),
                  g==DirectorPortrait.cheekPad(shape.fillHex,alpha:alpha) else { return nil }
            tone=paint
            core=HexColor.parse(stops[0].hex).a
            shoulder=HexColor.parse(stops[1].hex).a
            knee=stops[1].offset
        }

        func over(_ base:Pigment,at p:Vec2,in box:Rect) -> Pigment {
            let uv=Vec2((p.x-box.minX)/box.width,(p.y-box.minY)/box.height)
            let r=min(1,2*uv.distance(to:Vec2(0.5,0.5)))
            let alpha=r<knee ? core+(shoulder-core)*r/knee : shoulder*(1-r)/(1-knee)
            return base.blended(to:tone,amount:alpha)
        }
    }

    private struct ArtProbe {
        let slot:Int
        let layer:String
        let owner:String
        let ring:[Vec2]
        let bounds:Rect
        let field:TonalField?
        var pad:CheekPad? = nil
        var authored:DirectorScenery.ProductionContour? = nil

        /// Fully opaque graded paint belongs to the silhouette too.
        /// A translucent wash alone cannot bridge a structural gap.
        var structural:Bool {
            if field != nil { return true }
            guard let ink=authored,ink.opacity>=0.995 else { return false }
            let alpha=ink.stops.map { $0.1.a }.min() ?? min(ink.base.a,ink.end?.a ?? 1)
            return alpha*ink.opacity>=0.995
        }

        func contains(_ p:Vec2,includeEdge:Bool = true) -> Bool {
            guard bounds.contains(p),var a=ring.last else { return false }
            // One closed provider contour, evaluated by nonzero winding.
            // Registration witnesses need interior paint, not mere contact
            // between two contour boundaries on the same line.
            var winding=0
            for b in ring {
                let dx=b.x-a.x,dy=b.y-a.y
                let side=dx*(p.y-a.y)-dy*(p.x-a.x)
                if (abs(dx)>1e-9 || abs(dy)>1e-9) && abs(side)<=1e-7 &&
                    (p.x-a.x)*(p.x-b.x)+(p.y-a.y)*(p.y-b.y)<=1e-7 { return includeEdge }
                if a.y<=p.y && b.y>p.y && side>0 { winding += 1 }
                if b.y<=p.y && a.y>p.y && side<0 { winding -= 1 }
                a=b
            }
            return winding != 0
        }
    }

    // Validate the indexed face planes on the assembled, possibly
    // mirrored artwork. A small nose, eyelash, tuft or detached patch
    // cannot qualify simply by lying in the lower half of the head.
    static func jawSupport(_ ids:[Int],art:VectorArt,eye:Rect,lip:Rect) -> Bool {
        guard (1...4).contains(ids.count),Set(ids).count==ids.count,ids.allSatisfy(art.shapes.indices.contains)
        else { return false }
        for i in ids {
            let shape=art.shapes[i]
            let ring=LiveCloth.polygon(shape)
            let bounds=Rect.bounding(points:ring)
            guard ring.count>=3,shape.opacity>=0.99,HexColor.parse(shape.fillHex).a>=0.99,
                  shape.liquidHollow != true,bounds.width>=lip.width,bounds.height>=eye.height*2,
                  bounds.maxY>lip.center.y+lip.height*0.30 else { return false }
            let plane=ArtProbe(slot:i,layer:"头",owner:"头",ring:ring,bounds:bounds,field:nil)
            guard plane.contains(eye.center,includeEdge:false),
                  [-0.18,0,0.18].allSatisfy({ dx in
                      plane.contains(lip.center+Vec2(dx*lip.width,0),includeEdge:false) &&
                      plane.contains(lip.center+Vec2(dx*lip.width,0.23*lip.height),includeEdge:false)
                  }) else { return false }
        }
        return true
    }

    /// Require the entire swept box of a small expression drawing to sit
    /// on a broad painted face plane. Reject a concavity crossing the box
    /// even if all four corners happen to land on paint.
    static func supportsExpression(_ box:Rect,eye:Rect,lip:Rect,base:VectorArt) -> Bool {
        guard !box.isEmpty,!base.bounds.isEmpty else { return false }
        // Walk top-down. A fringe or a smaller foreground feature in
        // the swept box must not be covered by a new mark on deeper skin.
        for i in base.shapes.indices.reversed() {
            let shape=base.shapes[i]
            guard shape.opacity>0.01,HexColor.parse(shape.fillHex).a>0.01 else { continue }
            let ring=LiveCloth.polygon(shape)
            let bounds=Rect.bounding(points:ring)
            guard ring.count>=3,bounds.maxX>=box.minX,bounds.minX<=box.maxX,
                  bounds.maxY>=box.minY,bounds.minY<=box.maxY,var a=ring.last else { continue }
            for b in ring {
                // Segment against the two slabs of the swept rectangle.
                var lo=0.0,hi=1.0
                for (start,end,low,high) in [(a.x,b.x,box.minX,box.maxX),(a.y,b.y,box.minY,box.maxY)] {
                    let d=end-start
                    if abs(d)<1e-10 {
                        if start<low || start>high { hi = -1; break }
                    } else {
                        let x=(low-start)/d,y=(high-start)/d
                        lo=max(lo,min(x,y))
                        hi=min(hi,max(x,y))
                    }
                }
                if lo<=hi { return false }
                a=b
            }
            let plane=ArtProbe(slot:i,layer:"头",owner:"头",ring:ring,bounds:bounds,field:nil)
            guard plane.contains(box.center,includeEdge:false) else { continue }
            return shape.opacity>=0.99 && HexColor.parse(shape.fillHex).a>=0.99 && shape.liquidHollow != true &&
                bounds.width>=base.bounds.width*0.28 && bounds.height>=base.bounds.height*0.32 &&
                plane.contains(eye.center,includeEdge:false) && plane.contains(lip.center,includeEdge:false)
        }
        return false
    }

    private struct PlanePair:Hashable {
        let a:Int,b:Int
        init(_ x:Int,_ y:Int) { a=min(x,y);b=max(x,y) }
    }

    fileprivate struct PlaneEvidence {
        var largest=0
        var smaller=0
        var larger=0
        var edges=0
        var adjoining:Bool { edges>=4 }
        var region=[Int]()
        var visibleArea=[Int]()
    }

    /// A remote pair of bright/dark chips cannot provide modelling for
    /// the subject. Hidden original paint can connect a silhouette across
    /// an occluder. It contributes no area, pigment or edge to the proof.
    fileprivate static func planeEvidence<Ink:Equatable>(_ grid:[Ink?],side:Int,minimum:Int,
                                                        occluded:Set<Int> = [],
                                                        samePlane:((Ink,Ink)->Bool)? = nil,
                                                        halftone:((Ink,Ink,Ink)->Bool)? = nil,
                                                        distinct:(Ink,Ink)->Bool) -> PlaneEvidence {
        func adjacent(_ i:Int) -> [Int] {
            var out=[Int]()
            if i%side>0 { out.append(i-1) }
            if i%side<side-1 { out.append(i+1) }
            if i>=side { out.append(i-side) }
            if i+side<grid.count { out.append(i+side) }
            return out
        }
        // Deliberately no use of shape count, sketch scores or bounding
        // box overlap. Find actual connected silhouette + painted regions.
        func regions(sameTone:Bool) -> (slots:[Int],counts:[Int],colours:[Ink]) {
            var ids=Array(repeating:-1,count:grid.count),sizes=[Int](),colors=[Ink]()
            for i in grid.indices {
                guard ids[i]<0,let shade=grid[i] else { continue }
                let id=sizes.count
                var queue=[i],j=0
                ids[i]=id
                while j<queue.count {
                    for n in adjacent(queue[j]) where ids[n]<0 {
                        // Bound the entire patch relative to its seed.
                        // Comparing neighbouring pixels would allow an
                        // arbitrarily long ramp to become a single chip.
                        if let tone=grid[n] {
                            guard !sameTone || tone==shade || samePlane?(tone,shade)==true else { continue }
                        } else if sameTone || !occluded.contains(n) { continue }
                        ids[n]=id;queue.append(n)
                    }
                    j += 1
                }
                let visible=sameTone || occluded.isEmpty ? queue.count : queue.filter { grid[$0] != nil }.count
                sizes.append(visible)
                colors.append(shade)
            }
            return (ids,sizes,colors)
        }
        let body=regions(sameTone:false)
        guard let largest=body.counts.indices.max(by:{ body.counts[$0]<body.counts[$1] }) else { return PlaneEvidence() }
        let painted=regions(sameTone:true)
        var borders=[PlanePair:Int]()
        for i in grid.indices {
            let a=painted.slots[i]
            guard body.slots[i]==largest,a>=0,painted.counts[a]>=minimum else { continue }
            for j in adjacent(i) where j>i {
                let b=painted.slots[j]
                if b>=0,a != b,painted.counts[b]>=minimum,
                   distinct(painted.colours[a],painted.colours[b]),
                   let u=grid[i],let v=grid[j],distinct(u,v) {
                    borders[.init(a,b),default:0] += 1
                } else if let halftone,b>=0,a != b,painted.counts[b]<minimum {
                    // Permit exactly one painted sample between two broad
                    // planes, never a gap, occluder or disconnected swatch.
                    let next=j+(j-i)
                    guard next<grid.count,j-i==side || j%side<side-1 else { continue }
                    let c=painted.slots[next]
                    guard c>=0,c != a,painted.counts[c]>=minimum,
                          distinct(painted.colours[a],painted.colours[c]),
                          let u=grid[i],let v=grid[j],let w=grid[next],
                          distinct(u,w),halftone(v,u,w) else { continue }
                    borders[.init(a,c),default:0] += 1
                }
            }
        }
        var proof=PlaneEvidence(largest:body.counts[largest])
        for (pair,edges) in borders {
            let a=painted.counts[pair.a],b=painted.counts[pair.b]
            // Break ties by area so the live report is independent of
            // dictionary iteration order. Only the edge count gates art.
            let small=min(a,b),large=max(a,b)
            if (edges,small,large)>(proof.edges,proof.smaller,proof.larger) {
                proof=PlaneEvidence(largest:proof.largest,smaller:small,larger:large,edges:edges)
            }
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled,!proof.adjoining {
            let counts=painted.counts.sorted(by:>).prefix(6)
            print("Online paint regions · largest connected areas \(Array(counts)) · minimum \(minimum)")
        }
        #endif
        proof.region=body.slots
        proof.visibleArea=body.counts
        return proof
    }

    /// Paint through the model's 2/3-stop washes in source-over order.
    /// A transparent stroke by itself cannot establish a connected plane.
    /// The coverage must come from this anatomical owner, not the backdrop.
    private static func compositeInk(_ painter:[ArtProbe],through top:Int,point:Vec2,
                                     excludingHead skipped:Range<Int>?=nil,includeEdge:Bool=true) -> Pigment? {
        let owner=painter[top].owner
        var r=0.0,g=0.0,b=0.0,free=1.0
        for i in stride(from:top,through:0,by:-1) {
            let layer=painter[i]
            if layer.layer=="头",skipped?.contains(layer.slot)==true { continue }
            guard i==top || layer.contains(point,includeEdge:includeEdge) else { continue }
            if let wash=layer.authored {
                let c=wash.color(point)
                let opacity=c.a*wash.opacity
                if opacity<=0.0001 { continue }
                guard layer.owner==owner else { return nil }
                let fraction=free*opacity
                r+=c.r*fraction
                g+=c.g*fraction
                b+=c.b*fraction
                free-=fraction
            } else {
                guard layer.owner==owner,let field=layer.field else { return nil }
                let c=field.at(point,in:layer.bounds)
                r+=free*Double(c.r)/255
                g+=free*Double(c.g)/255
                b+=free*Double(c.b)/255
                free=0
            }
            if free<0.0001 {
                func byte(_ value:Double) -> Int { Int((max(0,min(1,value))*255).rounded()) }
                return Pigment(byte(r),byte(g),byte(b))
            }
        }
        return nil
    }

    // Distinct contiguous areas on a single, fully opaque graded path.
    // A gradual change has no abrupt 13-unit step at the boundary.
    // Use visible, composited samples only, even for the same layer.
    fileprivate struct RampEvidence {
        var path = -1
        var area=0
        var difference=0
        var crossings=0
        var accepted=false
        var lower=0,upper=0
        var sharp=0
        // A failed area test still has measurable geometry. Keep that
        // separately from the best pair that could actually be graded.
        var largestComponent=0
    }

    fileprivate static func rampEvidence<Ink>(_ grid:[Ink?],surface:[Int],side:Int,minimum:Int,
                                     visible:Int,scale:Int,separation:Int,celEdges:Bool=false,lightness:(Ink)->Int,
                                              distinct:(Ink,Ink)->Bool) -> RampEvidence {
        guard grid.count==side*side,surface.count==grid.count else { return RampEvidence() }
        func neighbours(_ i:Int) -> [Int] {
            var out=[Int]()
            if i>=side { out.append(i-side) }
            if i+side<grid.count { out.append(i+side) }
            if i%side != 0 { out.append(i-1) }
            if i%side != side-1 { out.append(i+1) }
            return out
        }
        let luma=grid.map { $0.map(lightness) ?? -1 }
        // Flood the darkest (or lightest) pixels in order. The first
        // connected set of sufficient size yields a conservative bound
        // for the entire patch, irrespective of an isolated highlight.
        func threshold(_ cells:[Int]) -> Int? {
            var parent=Array(repeating:-1,count:grid.count),sizes=Array(repeating:1,count:grid.count)
            func root(_ x:Int) -> Int {
                var i=x
                while parent[i] != i { i=parent[i] }
                return i
            }
            for i in cells {
                parent[i]=i
                var a=i
                for j in neighbours(i) where parent[j]>=0 {
                    var b=root(j)
                    if a==b { continue }
                    if sizes[a]<sizes[b] { swap(&a,&b) }
                    parent[b]=a
                    sizes[a]+=sizes[b]
                }
                if sizes[a]>=minimum { return i }
            }
            return nil
        }
        var marked=Array(repeating:false,count:grid.count),best=RampEvidence()
        var largest=0
        for seed in grid.indices where !marked[seed] && surface[seed]>=0 && grid[seed] != nil {
            let path=surface[seed]
            var cells=[seed],cursor=0
            marked[seed]=true
            while cursor<cells.count {
                let i=cells[cursor]
                for j in neighbours(i) where !marked[j] && surface[j]==path && grid[j] != nil {
                    marked[j]=true
                    cells.append(j)
                }
                cursor+=1
            }
            // A wash still needs a single large continuous patch. A hard
            // cel division can be shorter only on a verified main surface:
            // the caller has already excluded every detached component.
            largest=max(largest,cells.count)
            let broad=cells.count*100>=30*visible
            guard cells.count>=2*minimum,broad || celEdges else { continue }
            cells.sort { luma[$0]==luma[$1] ? $0<$1 : luma[$0]<luma[$1] }
            guard let a=threshold(cells),let b=threshold(Array(cells.reversed())),
                  let dark=grid[a],let light=grid[b] else { continue }
            let difference=luma[b]-luma[a],middle=(luma[b]+luma[a])/2
            var edges=0
            for i in cells where luma[i]<middle {
                for j in neighbours(i) where surface[j]==path && luma[j]>=middle && luma[j]-luma[i]<separation {
                    edges+=1
                }
            }
            let separated=difference>=separation && distinct(dark,light)
            var sharp=0
            if celEdges,separated,!broad || edges<4*scale {
                // A deliberate cel cut can be too abrupt to qualify as
                // a ramp. Require the two *actual* substantial patches
                // to meet. A bright fleck, a line over the skin, a gap
                // or an unrelated patch elsewhere cannot supply a join.
                func flood(from root:Int,bright:Bool) -> Set<Int> {
                    var queue=[root],cursor=0,region:Set<Int>=[root]
                    while cursor<queue.count {
                        for j in neighbours(queue[cursor]) where surface[j]==path && grid[j] != nil &&
                            (luma[j]>=middle)==bright && region.insert(j).inserted {
                            queue.append(j)
                        }
                        cursor+=1
                    }
                    return region
                }
                let low=flood(from:a,bright:false),high=flood(from:b,bright:true)
                if low.count>=minimum,high.count>=minimum {
                    var soft=0
                    for i in low {
                        for j in neighbours(i) where high.contains(j) {
                            if luma[j]-luma[i]<separation { soft+=1 }
                            else if let u=grid[i],let v=grid[j],distinct(u,v) { sharp+=1 }
                        }
                    }
                    if sharp>0 { edges=sharp+soft }
                }
            }
            let valid=separated && edges>=4*scale && (broad || sharp>=4*scale)
            let found=RampEvidence(path:path,area:cells.count,difference:max(0,difference),crossings:edges,
                                   accepted:valid,lower:luma[a],upper:luma[b],sharp:sharp,largestComponent:largest)
            if valid { return found }
            if found.area>best.area { best=found }
        }
        best.largestComponent=largest
        return best
    }

    /// Map the same connected components that failed the actual test,
    /// including the obscured paint that connects them. Report addresses
    /// and the closest pair of sampled edges. Never bridge a gap with ink.
    private static func separationMap(_ proof:PlaneEvidence,side:Int,box:Rect,top:[Int],hidden:Set<Int>,
                                      painter:[ArtProbe]) throws -> String {
        let count=side*side
        guard top.count==count,proof.region.count==count else { return "" }
        let order=proof.visibleArea.indices.sorted {
            let a=proof.visibleArea[$0],b=proof.visibleArea[$1]
            return a==b ? $0<$1 : a>b
        }
        guard let largest=order.first else { return "" }
        func point(_ i:Int) -> Vec2 {
            let x=box.minX+box.width*(Double(i%side)+0.5)/Double(side)
            let y=box.minY+box.height*(Double(i/side)+0.5)/Double(side)
            return Vec2(x,y)
        }
        func xy(_ p:Vec2) -> String {
            let a=DirectorInk.coordinate((p.x*10).rounded()/10),b=DirectorInk.coordinate((p.y*10).rounded()/10)
            return "("+a+","+b+")"
        }
        let labels=Array("ABCDEF")
        var symbol=[Int:Character](),summary=[String]()
        var limits=[Int:[Int]](),dominant=[Int:[Int:Int]]()
        for (i,id) in order.prefix(labels.count).enumerated() { symbol[id]=labels[i] }
        var grid=[String]()
        for y in 0..<side {
            var row=""
            for x in 0..<side {
                let n=y*side+x,id=proof.region[n]
                if hidden.contains(n) { row.append("~");continue }
                guard id>=0 else { row.append(".");continue }
                row.append(symbol[id] ?? "+")
                let label=top[n]
                if painter.indices.contains(label) { dominant[id,default:[:]][label,default:0]+=1 }
                if x==0 || y==0 || x==side-1 || y==side-1 ||
                    proof.region[n-1] != id || proof.region[n+1] != id ||
                    proof.region[n-side] != id || proof.region[n+side] != id {
                    limits[id,default:[]].append(n)
                }
            }
            grid.append(row)
        }
        func address(_ i:Int) -> String {
            let j=top[i]
            return painter.indices.contains(j) ? painter[j].layer+"#"+String(painter[j].slot) : ""
        }
        for (k,id) in order.prefix(labels.count).enumerated() {
            try Task.checkCancellation()
            let names=(dominant[id] ?? [:]).sorted { a,b in
                a.value==b.value ? a.key<b.key : a.value>b.value
            }.prefix(3).map { painter[$0.key].layer+"#"+String(painter[$0.key].slot) }
            var note="\(labels[k]) \(proof.visibleArea[id]) 格 "+names.joined(separator:" ")
            if id != largest,let island=limits[id],let main=limits[largest] {
                var d=Double.infinity,jump=""
                for i in island {
                    let p=point(i)
                    for j in main {
                        let delta=p.distance(to:point(j))
                        if delta<d {
                            d=delta
                            jump=address(i)+xy(p)+" ↔ "+address(j)+xy(point(j))
                        }
                    }
                }
                if !jump.isEmpty { note+=" 最近边缘 "+jump }
            }
            summary.append(note)
        }
        // Expose which specific marks (not just the largest layer)
        // cost the artist readability, in the same measured coordinates.
        var blockers=[String:[Int]]()
        for i in hidden where top.indices.contains(i) {
            let name=address(i)
            if !name.isEmpty { blockers[name,default:[]].append(i) }
        }
        let ordered=blockers.keys.sorted {
            let a=blockers[$0]?.count ?? 0,b=blockers[$1]?.count ?? 0
            return a==b ? $0<$1 : a>b
        }
        for name in ordered.prefix(6) {
            guard let cells=blockers[name],let start=cells.min(),let end=cells.max(),
                  let left=cells.map({ $0%side }).min(),let right=cells.map({ $0%side }).max() else { continue }
            let a=point(start/side*side+left),b=point(end/side*side+right)
            summary.append("遮挡者 \(name) 覆盖 \(cells.count) 格，受遮挡区域外框 "+xy(a)+" 至 "+xy(b))
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            let areas=order.prefix(6).map { proof.visibleArea[$0] }
            print("Online silhouette split · \(areas) visible · \(hidden.count) occluded samples · \(min(labels.count,order.count)) addressed regions · \(blockers.count) blocking paths")
        }
        #endif
        let boxStart=xy(Vec2(box.minX,box.minY)),boxEnd=xy(Vec2(box.maxX,box.maxY))
        return "\n实际合成连通域。测量坐标从 \(boxStart) 到 \(boxEnd)，逐行向下。字母为不同连通块，+ 为微小块，~ 表示被遮挡的原画，点为空白。层名#笔号从零开始。坐标为格心，并非要求添加笔画的点。请按设计修正原本应该相连的轮廓。\n"+summary.joined(separator:"\n")+"\n"+grid.joined(separator:"\n")
    }

    /// A glaze over skin is part of the same volume only when its
    /// visible paint and every contributing layer down to the opaque
    /// support were identified as skin by this artist. The colour itself
    /// comes from compositeInk. A hair lock, eye, unbacked translucent
    /// patch or pigment on another layer must break connectivity.
    private static func faceStack(_ painter:[ArtProbe],top:Int,at p:Vec2,ids:Set<Int>) -> [Int]? {
        var used=[Int]()
        for index in stride(from:top,through:0,by:-1) {
            let probe=painter[index]
            guard index==top || probe.contains(p) else { continue }
            if let layer=probe.authored,layer.color(p).a*layer.opacity<=0.0001 { continue }
            guard probe.layer=="头",ids.contains(probe.slot),probe.contains(p,includeEdge:false) else { return nil }
            used.append(probe.slot)
            if probe.structural { return used }
            guard probe.authored != nil else { return nil }
        }
        return nil
    }

    private static func torsoOrHeadProof(_ part:DirectorPart,painter:[ArtProbe],scale:Int=1) throws -> Int {
        let side=24*scale
        // A control handle beyond the silhouette is not paint. It must
        // not dilute coverage or reduce the resolution of this audit.
        let box=part.inkIndex != nil ? DirectorInk.paintBox(part.art.shapes) : part.art.bounds
        var frontIDs=Array(repeating:-1,count:side*side)
        var glazed=0
        var exposure=[String:[Int:Int]]()
        var occluded=Set<Int>(),covers=[String:Int]()
        guard !box.isEmpty else { throw DirectionFailure("原画的\(part.joint)没有可核对的体积。") }
        var grid=[Pigment?]()
        var surface=Array(repeating:-1,count:side*side)
        for y in 0..<side {
            try Task.checkCancellation()
            for x in 0..<side {
                let p=Vec2(box.minX+box.width*(Double(x)+0.5)/Double(side),
                           box.minY+box.height*(Double(y)+0.5)/Double(side))
                // Unsupported visible paint still occludes the underlying
                // swatch. Do not award volume to a fully hidden shadow.
                guard let index=painter.lastIndex(where:{ $0.contains(p) }) else { grid.append(nil);continue }
                let front=painter[index]
                frontIDs[grid.count]=index
                if front.owner != part.joint {
                    if part.inkIndex != nil,front.structural,
                       painter[..<index].contains(where:{ $0.owner==part.joint && $0.structural && $0.contains(p,includeEdge:false) }) {
                        occluded.insert(grid.count)
                        covers[front.layer,default:0]+=1
                    }
                    grid.append(nil)
                    continue
                }
                exposure[front.layer,default:[:]][front.slot,default:0]+=1
                if front.authored != nil {
                    let c=compositeInk(painter,through:index,point:p)
                    if c != nil {
                        glazed+=1
                        if part.inkIndex != nil,front.structural,(front.authored?.stops.count ?? 0)>=2,
                           front.contains(p,includeEdge:false) { surface[grid.count]=index }
                    }
                    grid.append(c)
                } else if let material=front.field {
                    grid.append(material.at(p,in:front.bounds))
                } else if let pad=front.pad,
                          let base=painter[..<index].last(where:{ $0.contains(p) }),
                          base.owner==front.owner,base.layer==front.layer,let material=base.field {
                    grid.append(pad.over(material.at(p,in:base.bounds),at:p,in:front.bounds))
                    glazed+=1
                } else { grid.append(nil) }
            }
        }
        let seen=grid.compactMap { $0 }.count
        let minimum=max(14*scale*scale,(seen*8+99)/100)
        // Treat a narrow wash consistently on all artwork. A bounded
        // ±6 range from a fixed seed cannot span the 13-unit lightness
        // step. Both seed colours AND the actual boundary must pass.
        let proof=planeEvidence(grid,side:side,minimum:minimum,occluded:occluded,
                                samePlane:{ $0.distance($1)<=6 },
                                halftone:{ $0.liesBetween($1,$2) }) { $0.distinguishesPlane($1) }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            if glazed>0 { print("Online cheek pad · \(glazed) samples · grid \(side)") }
            if !occluded.isEmpty {
                print("Online silhouette · \(part.joint) · \(occluded.count) behind other layers · \(proof.largest)/\(seen) linked visible samples")
            }
            print("Online planes · \(part.joint) · \(seen) visible · minimum \(minimum) · \(proof.smaller)+\(proof.larger) samples · \(proof.edges) edges")
        }
        #endif
        let maxSilhouette=proof.largest
        guard seen>=96*scale*scale,maxSilhouette*100 >= seen*72 else {
            if scale==1,part.inkIndex != nil {
                _=try torsoOrHeadProof(part,painter:painter,scale:2)
                return seen
            }
            let biggest=covers.keys.filter(DirectorPartLayout.valid).sorted().max { (covers[$0] ?? 0)<(covers[$1] ?? 0) }
            let obstruction=biggest.map { "最大遮挡来自 \($0) 层，覆盖 \(covers[$0] ?? 0) 格。" } ?? ""
            let goal=96*scale*scale
            let note="\(side)×\(side) 取样中可见 \(seen) 格，至少需 \(goal) 格。最大连通轮廓占 \(100*maxSilhouette/max(1,seen))%，至少需 72%。"
            let layers=seen<goal && (biggest.flatMap { covers[$0] } ?? 0)>=goal-seen ? [part.joint]+[biggest].compactMap { $0 } : [part.joint]
            let detail=part.inkIndex==nil ? "" : try separationMap(proof,side:side,box:box,top:frontIDs,hidden:occluded,painter:painter)
            throw DirectionFailure("原画精制 · \(part.joint)可见填色过碎或被遮挡。"+note+obstruction+"保留连贯的大轮廓，在遮挡下也画出完整形体。"+detail,redraw:.parts(layers))
        }
        let refined=(part.portrait?.paintRevision ?? 0)>=2 || part.portrait?.profileRevision==1
        if scale==1,(part.portrait==nil || (part.joint=="头" && refined)),!proof.adjoining {
            // A cell centre can land on the eyelash or a thin strand,
            // breaking a broad continuous cheek into separate runs.
            // Double both axes together. Keep the same area fraction,
            // silhouette and minimum physical length of shared edge.
            _=try torsoOrHeadProof(part,painter:painter,scale:2)
            return seen
        }
        guard proof.edges>=4*scale else {
            var grading=""
            // Several washes and solid cel planes can describe one
            // continuous face. A small stroke inserted on top of a
            // gradient can fragment its path-ID map without erasing
            // the transition. Group only the exposed paint explicitly
            // declared by this artist, never similar colours on hair,
            // eyes, garments or the background. The biggest connected
            // silhouette determines eligibility, even under occlusion.
            if part.joint=="头",part.inkIndex != nil,let face=part.inkFace,
               face.faceSurface.count>1,scale>1,let main=proof.visibleArea.firstIndex(of:proof.largest) {
                let ids=Set(face.faceSurface)
                var material=Array(repeating:-1,count:grid.count),sources=Set<Int>()
                var colour=[Int:[Int]](),overlays=0
                for cell in frontIDs.indices where proof.region[cell]==main {
                    let j=frontIDs[cell]
                    guard let paint=grid[cell],painter.indices.contains(j) else { continue }
                    let x=(Double(cell%side)+0.5)/Double(side),y=(Double(cell/side)+0.5)/Double(side)
                    let p=Vec2(box.minX+box.width*x,box.minY+box.height*y)
                    guard let stack=faceStack(painter,top:j,at:p,ids:ids),let slot=stack.first else { continue }
                    material[cell]=0
                    sources.formUnion(stack)
                    if stack.count>1 { overlays+=1 }
                    colour[slot,default:[]].append(paint.lightness)
                    #if ANIMUSE_GLM_LIVE
                    if stack.count>1 {
                        guard let base=stack.last,
                              painter[..<j].contains(where:{ $0.layer=="头" && $0.slot==base && $0.structural &&
                                  $0.contains(p,includeEdge:false) }),
                              stack.allSatisfy(ids.contains),compositeInk(painter,through:j,point:p)==paint else {
                            throw DirectorInk.required
                        }
                    }
                    #endif
                }
                if !colour.isEmpty {
                    let values=colour.keys.sorted().prefix(12).compactMap { id -> String? in
                        guard let row=colour[id],!row.isEmpty else { return nil }
                        let median=row.sorted()[row.count/2]
                        return "#\(id) \(row.count) / \(Int((Double(median)/100).rounded()))"
                    }
                    grading+=" 主轮廓上可见的脸部色面按笔号、露出格数 / 亮度中值列出 "+values.joined(separator:", ")+"。全头可见 \(seen) 格，每个独立亮暗面至少 \(minimum) 个相连格。"
                }
                if sources.count>1 {
                    let joint=rampEvidence(grid,surface:material,side:side,minimum:minimum,visible:seen,scale:scale,
                        separation:1300,celEdges:true,lightness:{ $0.lightness },distinct:{ $0.distinguishesPlane($1) })
                    #if ANIMUSE_GLM_LIVE
                    let hits=material.filter { $0>=0 }.count
                    guard hits==colour.values.reduce(0,{ $0+$1.count }),overlays<=hits,
                          joint.largestComponent<=hits,joint.largestComponent>=joint.area else { throw DirectorInk.required }
                    print("Online face pigment · \(hits) visible · \(overlays) glazed over support · \(joint.largestComponent) continuous · \(2*minimum) needed for two patches")
                    print("Online face surface values · \(sources.count) submitted layers · \(joint.area)/\(seen) joined · separation \(joint.difference)/100 · \(joint.crossings) transitions · \(joint.sharp) cel edges · accepted \(joint.accepted)")
                    if joint.accepted {
                        guard joint.area>=2*minimum,joint.area*100>=30*seen || joint.sharp>=4*scale,
                              joint.difference>=1300,joint.crossings>=4*scale,
                              (0...joint.crossings).contains(joint.sharp),
                              sources.isSubset(of:ids),joint.lower+1300<=joint.upper else { throw DirectorInk.required }
                    }
                    #endif
                    if joint.accepted { return seen }
                    if joint.largestComponent<2*minimum {
                        grading+=" 当前脸面最大连续区域仅 \(joint.largestComponent) 格，少于两色面合计所需的 \(2*minimum) 格。仅改变这里的亮度无法达成。检查遮挡、漏报的皮肤叠色，或在另一块可见的大面上处理光影。"
                    } else {
                        grading+=" 脸面最大连续区域 \(joint.largestComponent) 格。两块相连的大色面实际亮度差 \(String(format:"%.2f",Double(joint.difference)/100))，明暗交界采样 \(joint.crossings)（硬边 \(joint.sharp)），至少 \(4*scale)。"
                    }
                }
            }
            if part.inkIndex != nil,glazed>0 {
                let ramp=rampEvidence(grid,surface:surface,side:side,minimum:minimum,visible:seen,scale:scale,
                                          separation:1300,lightness:{ $0.lightness },distinct:{ $0.distinguishesPlane($1) })
                if painter.indices.contains(ramp.path) {
                    let source=painter[ramp.path]
                    #if ANIMUSE_FILM_HOST
                    if GLM54LiveTest.enabled {
                        print("Online visible shading · \(part.joint) · slot \(source.slot) · area \(ramp.area)/\(seen) · end patches >=\(minimum) · separation \(ramp.difference)/100 · transitions \(ramp.crossings) · accepted \(ramp.accepted)")
                    }
                    #endif
                    if ramp.accepted { return seen }
                    let measured=String(format:"%.2f",Double(ramp.difference)/100)
                    grading+="\(source.layer) 第 \(source.slot+1) 笔渐变有 \(ramp.area)/\(seen) 个可见采样点。去掉遮挡后，两端各至少 \(minimum) 点的大色面实测亮度差 \(measured)/255，至少需 13，过渡相邻点对 \(ramp.crossings)，至少需 \(4*scale)。这是成画上的测量，端色本身需要留够余量。"
                }
            }
            // A coat or a lock can completely cover its owner's paint.
            // Direct the request to the layer with the broadest VISIBLE
            // contour, never to a hidden surface just because it owns a rig.
            var target=part.joint,slot=0,samples=0
            for name in exposure.keys.sorted() {
                guard DirectorPartLayout.valid(name),let cells=exposure[name] else { continue }
                for number in cells.keys.sorted() {
                    if let count=cells[number],count>samples {
                        target=name;slot=number;samples=count
                    }
                }
            }
            let share=100*samples/max(1,seen)
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled { print("Online exposed layer · \(target) · path \(slot) · \(share)%") }
            #endif
            let shares=(exposure[target] ?? [:]).sorted {
                $0.value==$1.value ? $0.key<$1.key : $0.value>$1.value
            }.prefix(6).map { "\($0.key)=\(100*$0.value/max(1,seen))%" }.joined(separator:", ")
            let note="合成后，\(target) 层第 \(slot+1) 笔（下标 \(slot)）可见面积最大，占约 \(share)%。各笔下标与可见占比 \(shares)。"
            let correction:DirectorInk.Correction=part.inkIndex != nil && share>=30 && slot>=0 ?
                .shade(target,slot) : .parts([target])
            throw DirectionFailure("原画精制 · \(part.joint)可见明暗不足。"+note+grading+"按形体安排相接的亮暗面，两面各占可见区至少 8%，亮度差至少 13。也可在占比至少 30% 的连续材质用 shading 或 pigment 渐变，让两端有足够面积和明暗差。按当前画板支持的指令交稿。",redraw:correction,
                                   close:target=="头" ? (share>=30 ? .gradient(slot) : .plane(slot)) : nil)
        }
        return seen
    }

    /// In refinement a submitted five-digit rig must survive path cleanup
    /// and binding. An absent hand specification still permits a fist, a
    /// hidden hand, a mitten or a non-human limb.
    static func requireHandDeclarations(_ pieces:[Piece],in parts:[DirectorPart]) throws {
        for piece in pieces where piece.declaresFingers || piece.fingers != nil {
            if piece.fingers?.isEmpty==true { continue }
            guard ["近臂","远臂"].contains(piece.part),piece.fingers?.count==5,
                  parts.first(where:{ $0.joint==piece.part })?.fingers?.count==5 else {
                throw DirectionFailure("原画精制 · fingers 需要从拇指到小指的五组独立轮廓，指根落在掌面，指尖落在本指内。请核对路径序号和腕掌标记。非张开的手请省略此项。",redraw:.parts([piece.part]))
            }
        }
    }

    /// Nonzero winding of real filled curves. The palm and skeleton checks
    /// share the scan converter but choose separate supports and resolution.
    private static func coverage(_ paint:[ArtProbe],origin:Vec2,step:Double,width:Int,height:Int) throws -> [Bool] {
        var cells=Array(repeating:false,count:width*height)
        for plane in paint {
            try Task.checkCancellation()
            let ring=plane.ring,bounds=plane.bounds
            guard let tail=ring.last else { continue }
            for row in 0..<height {
                let y=origin.y+Double(row)*step
                guard y>=bounds.minY,y<bounds.maxY else { continue }
                var edges=[(Double,Int)](),a=tail
                for b in ring {
                    if (a.y<=y && y<b.y) || (b.y<=y && y<a.y) {
                        let x=a.x+(y-a.y)*(b.x-a.x)/(b.y-a.y)
                        edges.append((x,b.y>a.y ? 1 : -1))
                    }
                    a=b
                }
                edges.sort { $0.0<$1.0 }
                var winding=0,cursor=0
                for col in 0..<width {
                    let x=origin.x+Double(col)*step
                    while cursor<edges.count,edges[cursor].0<=x {
                        winding+=edges[cursor].1
                        cursor+=1
                    }
                    if winding != 0 { cells[row*width+col]=true }
                }
            }
        }
        return cells
    }

    /// True contact must reach the main material of both parts. A separate
    /// dab around a pivot can pass local overlap yet leave a hole behind it.
    /// Follow four-connected paint. Fixed children share the owner's motion.
    private struct SupportIsland {
        let origin:Vec2
        let pitch:Double
        let width,height:Int
        let filled:[Bool]
        let indices:[Int]

        init?(_ marks:[ArtProbe],owner:String) throws {
            let points=marks.flatMap(\.ring)
            guard !points.isEmpty else { return nil }
            let frame=Rect.bounding(points:points)
            let span=max(frame.width,frame.height)
            guard !frame.isEmpty,span.isFinite,span>0,span<=1400 else { return nil }
            let step=max(0.8,span/384)
            let w=Int(ceil(frame.width/step))+4,h=Int(ceil(frame.height/step))+4
            let start=Vec2(frame.minX,frame.minY)-Vec2(1.5,1.5)*step
            var mask=try DirectorDrawing.coverage(marks,origin:start,step:step,width:w,height:h)
            let base=marks.filter { $0.layer==owner }
            let core=try base.count==marks.count ? mask :
                DirectorDrawing.coverage(base,origin:start,step:step,width:w,height:h)
            var best=[Int](),score=0
            for seed in mask.indices where mask[seed] {
                var queue=[seed],cursor=0,area=0
                mask[seed]=false
                while cursor<queue.count {
                    if cursor.isMultiple(of:1024) { try Task.checkCancellation() }
                    let i=queue[cursor]
                    cursor+=1
                    if core[i] { area+=1 }
                    // The empty border ensures no horizontal row wrapping.
                    for target in [i-w,i+w,i-1,i+1] where mask.indices.contains(target) && mask[target] {
                        mask[target]=false
                        queue.append(target)
                    }
                }
                if area>score { score=area; best=queue }
            }
            guard !best.isEmpty else { return nil }
            for i in best { mask[i]=true }
            self.origin=start; self.pitch=step; self.width=w; self.height=h
            self.indices=best; self.filled=mask
        }

        func point(_ i:Int) -> Vec2 {
            origin+Vec2(Double(i%width),Double(i/width))*pitch
        }
        func holds(_ p:Vec2) -> Bool {
            let cell=(p-origin)/pitch
            guard cell.x>=0,cell.y>=0,cell.x<Double(width)-0.5,cell.y<Double(height)-0.5 else { return false }
            return filled[Int(cell.y.rounded())*width+Int(cell.x.rounded())]
        }
        func closest(to p:Vec2) -> Vec2 {
            var best=point(indices[0]),gap=best.distance(to:p)
            for i in indices {
                let q=point(i),d=q.distance(to:p)
                if d<gap { gap=d;best=q }
            }
            return best
        }
    }

    // Measure disconnected painted islands, including two separate
    // masses on a single animated layer. Touching bounding boxes or
    // one attached component cannot vouch for the others.
    private struct JoinedPaint {
        var lost=0
        var total=0
        var largest=0
        var mark=Vec2.zero
        var share:Double { Double(lost)/Double(max(1,total)) }

        init(_ strokes:[ArtProbe],on driver:SupportIsland) throws {
            let points=strokes.flatMap(\.ring)
            guard !points.isEmpty else { return }
            let box=Rect.bounding(points:points)
            let step=max(0.65,max(box.width,box.height)/128)
            guard !box.isEmpty,step.isFinite,step>0 else { return }
            let w=Int(ceil(box.width/step))+4,h=Int(ceil(box.height/step))+4
            let origin=Vec2(box.minX-1.5*step,box.minY-1.5*step)
            var ink=try DirectorDrawing.coverage(strokes,origin:origin,step:step,width:w,height:h)
            for start in ink.indices where ink[start] {
                ink[start]=false
                var queue=[start],cursor=0,touch=false
                while cursor<queue.count {
                    let i=queue[cursor]
                    cursor+=1
                    if !touch {
                        let p=origin+Vec2(Double(i%w),Double(i/w))*step
                        touch=driver.holds(p)
                    }
                    for q in [i-1,i+1,i-w,i+w] where ink.indices.contains(q) && ink[q] {
                        ink[q]=false
                        queue.append(q)
                    }
                }
                total+=queue.count
                if !touch {
                    lost+=queue.count
                    if queue.count>largest {
                        largest=queue.count
                        mark=origin+Vec2(Double(start%w),Double(start/w))*step
                    }
                }
            }
        }
    }

    /// The independent transform is applied before the common motion
    /// of the parent bone. Compare both paints in that local frame.
    static func verifyAttachments(_ parts:[DirectorPart],cuts:[Range<Int>],offset:Int) throws {
        let painter=try artPainter(parts,angle:nil)
        let fixed=Set(parts.filter { $0.inkMovement==nil }.map(\.joint))
        let clock=FrameClock(nominal:24)
        var budget=160_000,checks=0,readings=0
        var failures=[String](),labels=[String]()
        func point(_ p:Vec2) -> String { "[\(Int(p.x.rounded())),\(Int(p.y.rounded())-offset)]" }

        for part in parts {
            guard let motion=part.inkMovement,motion.displacementUnit==nil,
                  let owner=DirectorPartLayout.freeOwner(part.joint) else { continue }
            if motion.overEyes != nil,owner != "头" {
                throw DirectionFailure("仅允许头部编号层在特意遮眼的镜头中指定 movement.overEyes。",redraw:.actorMotion([part.joint]))
            }
            let fixedPaint=painter.filter { $0.owner==owner && fixed.contains($0.layer) && $0.structural }
            let driver=try SupportIsland(fixedPaint,owner:owner)
            let original=painter.filter { $0.layer==part.joint && $0.structural }
            let joined=try driver.map { try JoinedPaint(original,on:$0) }
            var eyes=[(index:Int,sites:[Vec2])]()
            if owner=="头",let head=parts.first(where:{ $0.joint=="头" }),
               (part.inkIndex ?? -1)>(head.inkIndex ?? -1) {
                let groups=head.eyeGroups ?? head.profileEye.map { [$0] } ?? []
                for (i,g) in groups.enumerated() {
                    guard g.range(in:head.art) != nil,let span=g.boxes(in:head.art)?.eye else { continue }
                    let end=g.first+g.eye
                    let range=(g.pupil>0 ? end-g.pupil : g.first)..<end
                    let box=g.pupil==0 ? span : DirectorInk.paintBox(Array(head.art.shapes[range]))
                    let seen=readEye(range,in:box,painter:painter,composite:true,resolution:g.pupil==0 ? 6 : 18).seen
                    if seen.count>=(g.pupil==0 ? 2 : 18) { eyes.append((i,seen.map(\.point))) }
                }
            }
            var layer=Layer(name:part.joint,kind:.vector,order:0,art:part.art,pivot:part.pivot,
                            bounds:part.art.bounds,bindingMode:.rigid)
            layer.tags.append("director:issued-layer")
            try motion.bake(&layer,shots:cuts,clock:clock,budget:&budget,attachment:nil)
            var broken=false,covered=Set<Int>()
            for (j,cut) in cuts.enumerated() {
                try Task.checkCancellation()
                let keys=motion.keys.filter { $0[0]==j+1 }
                // Explicit poses plus intervening poses. Also read the
                // held pose on a cut with no independent motion.
                var percents=Set(keys.map { Double($0[1]) })
                for (a,b) in zip(keys,keys.dropFirst()) {
                    percents.insert(Double(a[1]+b[1])*0.5)
                }
                if keys.isEmpty { percents.insert(0) }
                for percent in percents.sorted() {
                    let frame=Double(cut.lowerBound)+Double(cut.count-1)*percent/100
                    let time=frame/clock.rate
                    let opacity=layer.anim.opacity.value(at:time)
                    guard opacity>=0.1,let art=layer.vectorArt(at:time) else { continue }
                    checks+=1
                    let location="\(part.joint) 第 \(j+1) 镜 \(percent)%"
                    if !broken,let driver,let joined,joined.total>=12 {
                        let paint=try artPainter([part.withArt(art)],angle:nil).filter(\.structural)
                        let sample=try JoinedPaint(paint,on:driver)
                        if sample.largest>=12,sample.share>joined.share+0.12 {
                            broken=true
                            failures.append(location+" 约 \(Int((sample.share*100).rounded()))% 的可见色面脱离 \(owner)。检查 \(point(sample.mark)) 附近的形体。")
                        }
                    }
                    if !eyes.isEmpty,motion.overEyes?.contains(j+1) != true {
                        let marks=art.shapes.map(DirectorScenery.ProductionContour.init)
                        for eye in eyes where !covered.contains(eye.index) {
                            readings+=1
                            let clear=eye.sites.filter { p in
                                var transmission=1.0
                                for shape in marks where shape.contains(p) {
                                    transmission*=1-shape.opacity*shape.color(p).a
                                }
                                return opacity*(1-transmission)<0.90
                            }
                            if clear.count*5<eye.sites.count {
                                covered.insert(eye.index)
                                let spot=eye.sites[eye.sites.count/2]
                                failures.append(location+" 在第 \(eye.index+1) 只眼 \(point(spot)) 仅剩 \(clear.count)/\(eye.sites.count) 个眼部样本可见。")
                            }
                        }
                    }
                }
            }
            if broken || !covered.isEmpty {
                labels.append(part.joint)
                #if ANIMUSE_GLM_LIVE
                if GLM54LiveTest.enabled {
                    print("Online attachment fault · part \(part.inkIndex ?? -1) · separated \(broken) · covered eyes \(covered.sorted())")
                }
                #endif
            }
        }
        #if ANIMUSE_GLM_LIVE
        if GLM54LiveTest.enabled {
            print("Online attachment exposure · \(checks) poses · \(readings) eye checks · \(labels.count) moving layers to revise")
        }
        #endif
        guard !labels.isEmpty else { return }
        let note="按原画坐标重交 movement。保持连接与事件，复核转轴和位移。可用四坐标 pivot 让近端固定、远端随动。眼睛若因剧情刻意被遮挡，在 movement.overEyes 登记镜号。"
        throw DirectionFailure(failures.joined(separator:" ")+note,redraw:.actorMotion(labels))
    }

    private static func verifyBodyContact(_ parts:[DirectorPart],painter:[ArtProbe],turns:Set<Int>) throws {
        let fixed=Set(parts.filter { $0.inkMovement==nil }.map(\.joint))
        func support(_ joint:String) throws -> SupportIsland? {
            let marks=painter.filter { $0.owner==joint && fixed.contains($0.layer) && $0.structural }
            return try SupportIsland(marks,owner:joint)
        }
        guard let torso=try support("躯干") else {
            throw DirectionFailure("躯干需要实际的连通底色。",redraw:.parts(["躯干"]))
        }
        var seams=[String](),targets=[String](),proofs=0
        func mark(_ p:Vec2) -> String { "[\(Int(p.x.rounded())),\(Int(p.y.rounded()))]" }
        for part in parts where part.joint=="头" || part.limb != nil {
            try Task.checkCancellation()
            guard let plate=try support(part.joint) else { continue }
            let joint=part.pivot
            let angles=part.joint=="头" ? turns.union([0]).sorted() : [0]
            let radius=part.joint=="头" ? 32.0 : 24.0
            let seeds=plate.indices.compactMap { i -> Vec2? in
                let v=plate.point(i)-joint
                return v.dot(v)<=radius*radius ? v : nil
            }
            for angle in angles {
                let radians=Double(angle)*Angle.deg2rad
                var area=0.0
                for v in seeds where torso.holds(joint+v.rotated(by:radians)) {
                    area+=plate.pitch*plate.pitch
                    if area>=3 { break }
                }
                if area>=3 { proofs+=1; continue }
                var edge=torso.closest(to:joint),tip=joint
                for _ in 0..<2 {
                    let q=joint+(edge-joint).rotated(by:-radians)
                    tip=joint+(plate.closest(to:q)-joint).rotated(by:radians)
                    edge=torso.closest(to:tip)
                }
                // Show the actual posed support islands. A plate-wide
                // bounding box or a decorative stroke can hide this gap.
                // Give positions relative to the solved pivot so the same
                // observation remains useful after draft registration.
                let target=part.joint=="头" ? "躯干" : part.joint
                if !targets.contains(target) { targets.append(target) }
                var panel=[String]()
                for y in -8...8 {
                    var row=""
                    for x in -8...8 {
                        let offset=Vec2(Double(x*3),Double(y*3))
                        let moving=plate.holds(joint+offset.rotated(by:-radians))
                        let fixed=torso.holds(joint+offset)
                        row+=moving ? (fixed ? "*" : "P") : (fixed ? "T" : ".")
                    }
                    panel.append(row)
                }
                let context="。下面是该角度下的连通主色面。P 为\(part.joint)，T 为躯干，* 为重合，. 为空。中心是轴点，横向向右、纵向向下，每格 3 舞台单位。"
                let position="\(part.joint)轴点 \(mark(joint)) 在 \(angle)° 时，主色面边缘约 \(mark(tip))，躯干连续底色边缘约 \(mark(edge))"
                seams.append(position+context+"\n"+panel.joined(separator:"\n"))
                #if ANIMUSE_GLM_LIVE
                print("Online disconnected support · \(part.joint) · \(angle) degrees · distance \(tip.distance(to:edge))")
                #endif
                break
            }
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled { print("Online support seams · \(proofs) overlaps · \(seams.count) breaks · \(turns.count) keyed angles") }
        #endif
        guard seams.isEmpty else {
            let guide="接缝没有连到躯干主体。以下为落地后舞台坐标。按原稿坐标在指定层续画连通底色，让关节在这些角度下仍有交叠。孤立色块不能承托关节。\n"
            // For a moving limb repair that limb in the original joint
            // frame. Under a rotating head the support belongs to the trunk.
            let repair:DirectorInk.Correction = .seams(targets)
            throw DirectionFailure(guide+seams.joined(separator:"\n"),redraw:repair)
        }
    }

    /// A dot under each landmark is insufficient. Walk one connected
    /// region of non-digit paint from the wrist to the palm and knuckles.
    /// Rasterize only a bounded local patch; four-neighbour adjacency
    /// excludes islands touching at a single corner.
    private static func connectedPalm(_ part:DirectorPart,digits:[DirectorPart.Finger],paint:[ArtProbe]) throws -> Bool {
        guard let wrist=part.limb?.tip,let palm=part.limb?.end else { return false }
        var used=Set<Int>()
        for d in digits {
            guard let slots=d.slots(in:part.art) else { return false }
            used.formUnion(slots)
        }
        let sites=[wrist,palm]+digits.map(\.base)
        let box=Rect.bounding(points:sites)
        let span=max(box.width,box.height)
        guard span.isFinite,span>0,span<=1024 else { return false }
        let step=max(0.75,span/96)
        let width=Int(ceil(box.width/step))+18,height=Int(ceil(box.height/step))+18
        let origin=Vec2(box.minX,box.minY)-Vec2(8.5,8.5)*step
        let base=paint.filter { !used.contains($0.slot) && $0.structural }
        var cells=try coverage(base,origin:origin,step:step,width:width,height:height)
        let anchors=sites.map { p -> Set<Int> in
            let x=Int(((p.x-origin.x)/step).rounded()),y=Int(((p.y-origin.y)/step).rounded())
            var hits=Set<Int>()
            for row in (y-1)...(y+1) {
                for col in (x-1)...(x+1) where cells[row*width+col] { hits.insert(row*width+col) }
            }
            return hits
        }
        for seed in anchors[0] where cells[seed] {
            var queue=[seed],j=0
            cells[seed]=false
            while j<queue.count {
                if j.isMultiple(of:256) { try Task.checkCancellation() }
                let index=queue[j]
                j+=1
                for n in [index-width,index+width,index-1,index+1] where cells.indices.contains(n) &&
                    cells[n] && abs(n%width-index%width)<=1 {
                    cells[n]=false
                    queue.append(n)
                }
            }
            let component=Set(queue)
            if anchors.allSatisfy({ !$0.isDisjoint(with:component) }) { return true }
        }
        return false
    }

    /// The five rows describe an open rest pose, not the final clenched
    /// pose. Verify actual finger bodies independently of nail highlights.
    static func requireOpenHand(_ part:DirectorPart) throws {
        guard let digits=part.fingers else { return }
        let bad=DirectionFailure("原画精制 · \(part.joint)张开的手指须各自从掌面连到指尖，四指按顺序展开，拇指和小指不能异常拉长。请重绘交叉、重叠或断开的手指。",redraw:.parts([part.joint]))
        guard digits.count==5,part.withFingers(digits).fingers==digits else { throw bad }
        let paint=try artPainter([part],angle:nil)
        guard try connectedPalm(part,digits:digits,paint:paint) else {
            throw DirectionFailure("原画精制 · \(part.joint)腕点、掌心与五个指根没有连成同一片掌面。请在手指下补齐连续掌面，不能用孤立色点托住指根。",redraw:.parts([part.joint]))
        }
        let across=digits[4].base-digits[1].base
        guard across.length>=4 else { throw bad }
        let row=across.normalized
        for i in 2...4 {
            guard (digits[i].base-digits[i-1].base).dot(row)>0.4 else { throw bad }
        }
        let lengths=digits.map { $0.base.distance(to:$0.tip) }
        guard lengths[0]<=lengths[2]*1.12,lengths[4]<=lengths[2]*1.08 else { throw bad }
        func side(_ p:Vec2,_ d:DirectorPart.Finger) -> Double {
            (p-d.base).dot((d.tip-d.base).normalized.perpendicular)
        }
        let bodies=digits.map { digit -> ArtProbe in
            let shape=part.art.shapes[digit.first],ring=LiveCloth.polygon(shape)
            return ArtProbe(slot:digit.first,layer:part.joint,owner:part.joint,ring:ring,
                            bounds:Rect.bounding(points:ring),field:TonalField(shape))
        }
        // Non-crossing centre lines can still describe a mitten. Require
        // a visible interval of negative space near each adjacent pair.
        for i in 1..<4 {
            let a=digits[i],b=digits[i+1]
            let separated=[0.70,0.82,0.92].contains { t in
                let p=a.base.lerp(a.tip,t),q=b.base.lerp(b.tip,t)
                var clear=0
                for j in 1..<16 {
                    let mark=p.lerp(q,Double(j)/16)
                    if paint.contains(where:{ $0.contains(mark) }) { clear=0 }
                    else { clear+=1 }
                    if clear>=2 { return true }
                }
                return false
            }
            guard separated else {
                throw DirectionFailure("原画精制 · \(part.joint)相邻手指的外轮廓连成一片。请在张开手的指尖之间保留空隙，握拳或并指请省略 fingers。",redraw:.parts([part.joint]))
            }
        }
        for (i,digit) in digits.enumerated() {
            try Task.checkCancellation()
            for other in digits.prefix(i) {
                guard digit.tip.distance(to:other.tip)>=1.5,
                      side(other.base,digit)*side(other.tip,digit)>=0 ||
                      side(digit.base,other)*side(digit.tip,other)>=0 else { throw bad }
            }
            let surface=bodies[i]
            guard surface.field != nil,surface.ring.count>=3 else { throw bad }
            // Distinct metadata alone cannot turn five overpainted strips
            // into a readable hand. Allow webbing near the shared palm.
            let clear=[0.65,0.78,0.90].filter { t in
                let p=digit.base.lerp(digit.tip,t)
                return !bodies.contains { $0.slot != digit.first && $0.contains(p,includeEdge:false) }
            }
            guard clear.count>=2 else { throw bad }
            let offset=(digit.tip-digit.base).normalized.perpendicular*min(0.7,lengths[i]*0.07)
            let steps=max(10,Int(ceil(lengths[i])))
            var broad=0
            for j in 1..<steps {
                let p=digit.base.lerp(digit.tip,Double(j)/Double(steps))
                guard surface.contains(p,includeEdge:false) else { throw bad }
                if surface.contains(p-offset) && surface.contains(p+offset) { broad += 1 }
            }
            guard broad*2>=steps-1 else { throw bad }
        }
    }

    /// A thin cross-section follows each long bone. Allow a curved outer
    /// silhouette and overlapping fills, but not detached islands at the
    /// quarter-point probes. Sleeves and costume details do not count.
    private static func firstBreak(from a:Vec2,to b:Vec2,paint:[ArtProbe]) throws -> Vec2? {
        let span=a.distance(to:b)
        guard span.isFinite,span<=1024 else { throw DirectionFailure("肢体轴点坐标超出画布。") }
        guard span>=24 else { return nil }
        let steps=Int(ceil(span/2))
        let cross=(b-a).normalized.perpendicular*min(2.5,max(1.0,span*0.03))
        var reachable=Set(-3...3)
        for j in 1..<steps {
            if j.isMultiple(of:8) { try Task.checkCancellation() }
            let pivot=a.lerp(b,Double(j)/Double(steps))
            var next=Set<Int>()
            for lane in -3...3 where reachable.contains(lane) || reachable.contains(lane-1) || reachable.contains(lane+1) {
                let p=pivot+cross*Double(lane)
                if paint.contains(where:{ $0.contains(p,includeEdge:false) }) { next.insert(lane) }
            }
            if next.isEmpty { return pivot }
            reachable=next
        }
        return nil
    }

    /// Read one neutral native vector stack, never the raster render, camera
    /// or unobserved silhouettes. Rear plates use native rear paint order.
    @discardableResult
    static func requireOriginalArtQuality(_ parts:[DirectorPart],angle:DirectorBoard.ActorAngle? = nil,turns:Set<Int>? = nil) throws -> OriginalArtQuality {
        try DirectorPartLayout.check(parts)
        guard let head=parts.first(where:{ $0.joint=="头" }),let body=parts.first(where:{ $0.joint=="躯干" }),
              parts.reduce(0,{ $0+$1.art.shapes.count })<=Self.contourLimit(parts) else {
            throw DirectionFailure("原画精制需要完整的分层角色头部和躯干，不能以局部素材代替。")
        }
        let painter=try artPainter(parts,angle:angle)
        return try verifyOriginalArtQuality(parts,head:head,body:body,painter:painter,turns:turns)
    }

    /// The stack may include additional paths drawn by the artist under a
    /// moving part. Only layers actually accepted by the assembly can bear
    /// a joint. These contours have no slot in a visible paths array.
    private static func loadedPaint(_ parts:[DirectorPart],painter:[ArtProbe]) throws -> [ArtProbe] {
        guard DirectorPartLayout.issuedOrder(parts),parts.contains(where:{ $0.hiddenInk != nil }) else { return painter }
        var support=painter
        // Issued layers keep the same submitted order in every view.
        for layer in DirectorPartLayout.stack(parts,angle:nil) where layer.repair {
            try Task.checkCancellation()
            let name=layer.driver.joint
            for shape in layer.art.shapes {
                let ring=LiveCloth.polygon(shape)
                guard ring.count>=3,let field=TonalField(shape) else { continue }
                support.append(.init(slot:-1,layer:name,owner:name,ring:ring,bounds:Rect.bounding(points:ring),field:field))
            }
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled { print("Online hidden support · \(support.count-painter.count) accepted authored contours") }
        #endif
        return support
    }

    private static func verifyOriginalArtQuality(_ parts:[DirectorPart],head:DirectorPart,body:DirectorPart,
                                                  painter:[ArtProbe],turns:Set<Int>? = nil) throws -> OriginalArtQuality {
        let h=try torsoOrHeadProof(head,painter:painter),b=try torsoOrHeadProof(body,painter:painter)
        let eyes=head.eyeGroups ?? head.profileEye.map { [$0] } ?? []
        if !eyes.isEmpty {
            guard head.withEyes(eyes).eyeGroups==eyes else {
                let reason=head.eyeIssue(eyes) ?? "眼眉分组没有对应上最终头部图层。"
                throw DirectionFailure("原画精制 · "+reason,redraw:.parts(["头"]))
            }
            let proof=eyeExposure(head,painter:painter)
            if let failure=proof.firstIndex(where:{ !$0.visible }) {
                let sample=proof[failure]
                let site:DirectorInk.Correction=head.inkIndex==nil ? .parts(["头"]) : .eyeBinding(eyes.count)
                let why=sample.eye<3 ? "眼形仅 \(sample.eye)/36 格可见，至少需要 3 格" :
                    "可动瞳孔仅 \(sample.iris ?? 0)/36 格可见，至少需要 2 格"
                throw DirectionFailure("原画精制 · 标记的眼睛或可动瞳孔在最终画稿中不可见。第 \(failure+1) 组 \(why)。\(sample.cause)请检查眼白和瞳孔对比、发丝遮挡、眼下底色及路径顺序，只标记实际露出的眼睛。",redraw:site,close:.eye(failure))
            }
        }
        let support=try loadedPaint(parts,painter:painter)
        func anchored(_ labels:Set<String>,near site:Vec2,radius:Double,also:String? = nil) -> Bool {
            func painted(_ label:String,at p:Vec2) -> Bool {
                support.contains { $0.layer==label && $0.structural && $0.contains(p,includeEdge:false) }
            }
            var hits=0
            for y in -2...2 {
                for x in -2...2 {
                    let p=site+Vec2(Double(x)*radius/2,Double(y)*radius/2)
                    guard labels.contains(where:{ painted($0,at:p) }),
                          also.map({ painted($0,at:p) }) ?? true else { continue }
                    hits += 1
                    if hits>=3 { return true }
                }
            }
            // A narrow overlap can fall between adjacent sample rows.
            // Measure the same minimum fraction with staggered 1/4-cell
            // subdivisions over the same square. Never count a bounding box.
            guard hits<3 else { return true }
            var fine=0
            for y in 0..<20 {
                for x in 0..<20 {
                    let p=site+Vec2(Double(x)-9.5,Double(y)-9.5)*(radius/10)
                    guard labels.contains(where:{ painted($0,at:p) }),
                          also.map({ painted($0,at:p) }) ?? true else { continue }
                    fine+=1
                    if fine>=48 { return true }
                }
            }
            return false
        }
        let neck=anchored(["头"],near:head.pivot,radius:12,also:"躯干")
        let neckIssue="原画精制 · 颈部在轴点附近没有与躯干相叠的连续原画。当前头轴点在 (\(Int(head.pivot.x)),\(Int(head.pivot.y)))，请在这一带让头层下缘和躯干层上缘有至少 12×10 的实际重叠。肩颈接缝不能靠饰品遮挡。"
        if !neck,head.inkIndex==nil { throw DirectionFailure(neckIssue,redraw:.parts(["躯干","头"])) }
        var sites=0
        // A single delivery may have a gap on more than one limb. Report
        // all of them in native stage space before asking for fresh ink.
        var failures=[(name:String,reason:String)]()
        for part in parts where ["近臂","远臂","近腿","远腿"].contains(part.joint) {
            try requireOpenHand(part)
            guard let chain=part.limb else { continue } // No invented anatomical chain.
            try Task.checkCancellation()
            let art=[part.pivot,chain.hinge,chain.tip]+(chain.end.map { [$0] } ?? [])
            // The driven limb includes accepted underlying ink. A loose
            // overlay or rejected underpaint cannot support a pivot.
            var gaps=art.filter { !anchored([part.joint],near:$0,radius:8) }
            for (a,b) in zip(art,art.dropFirst()) {
                for t in [0.25,0.5,0.75] {
                    let site=a.lerp(b,t)
                    if !anchored([part.joint],near:site,radius:5) { gaps.append(site) }
                }
            }
            if !gaps.isEmpty {
                let addresses=gaps.prefix(6).map { "[\(Int($0.x.rounded())),\(Int($0.y.rounded()))]" }.joined(separator:",")
                failures.append((part.joint,"肢体轴点或连线在 "+addresses+" 附近缺少实际填色"))
                continue
            }
            let tissue=support.filter { $0.layer==part.joint && $0.structural }
            // Measure in both directions. Send the artist the two ends
            // of the interruption instead of proposing a shape or colour.
            // The palm/toe keeps the existing attachment and interval checks.
            var breaks=[String]()
            for (index,pair) in [(part.pivot,chain.hinge),(chain.hinge,chain.tip)].enumerated() {
                if let p=try firstBreak(from:pair.0,to:pair.1,paint:tissue) {
                    let q=try firstBreak(from:pair.1,to:pair.0,paint:tissue) ?? p
                    func address(_ site:Vec2) -> String { "[\(Int(site.x.rounded())),\(Int(site.y.rounded()))]" }
                    breaks.append("第 \(index+1) 段 "+address(p)+" 至 "+address(q))
                }
            }
            if !breaks.isEmpty {
                failures.append((part.joint,"骨节之间缺少连续底色，断处靠近"+breaks.joined(separator:"、")))
                continue
            }
            sites += art.count
        }
        // A clean seam cannot compensate for a break inside the same
        // limb. Conversely a disconnected shoulder should be reported
        // even when a foot already failed. Both tests read the same ink.
        var messages=[String](),targets=[String]()
        func request(_ name:String) {
            if !targets.contains(name) { targets.append(name) }
        }
        if !neck {
            request("躯干")
            messages.append(neckIssue)
        }
        if !failures.isEmpty {
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled {
                print("Online joint coverage · "+failures.map(\.name).joined(separator:" / "))
            }
            #endif
            failures.forEach { request($0.name) }
            let gaps=failures.map { $0.name+"的"+$0.reason }.joined(separator:"。")
            messages.append("原画精制 · "+gaps+"。按落地后的坐标测量。核对每层的 x、y 和 limb。每一段连线必须落在该部件连续的底色内部，即使衣服会遮住它。单独的袖片或鞋子不计入本层。")
        }
        if let turns,DirectorPartLayout.issuedOrder(parts) {
            do { try verifyBodyContact(parts,painter:support,turns:turns) }
            catch let failure as DirectionFailure {
                guard case let .seams(layers)?=failure.correction else { throw failure }
                layers.forEach(request)
                messages.append(failure.message)
            }
        }
        if !messages.isEmpty {
            let repair:DirectorInk.Correction
            if head.inkIndex==nil { repair = .parts(targets) }
            else { repair = .seams(targets) }
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled {
                print("Online joint review · \(messages.count) findings · \(targets.count) layers")
            }
            #endif
            throw DirectionFailure(messages.joined(separator:"\n"),redraw:repair)
        }
        return .init(headSamples:h,bodySamples:b,articulatedSites:sites)
    }

    private static func artPainter(_ parts:[DirectorPart],angle:DirectorBoard.ActorAngle?) throws -> [ArtProbe] {
        var painter=[ArtProbe](),segments=0
        for part in DirectorPartLayout.dressed(parts,rear:angle == .back) {
            try Task.checkCancellation()
            // Sample the same at-rest apertures as the camera. A hidden
            // part of an iris cannot prove pupil contrast or cover skin.
            let paint=part.art.hasLiquidShapes ? try part.art.resolvingLiquidShapes() : part.art
            for (slot,shape) in paint.shapes.enumerated() {
                guard shape.opacity>=0.01,
                      shape.gradient != nil || shape.paintStyle != nil || HexColor.parse(shape.fillHex).a>=0.01 else { continue }
                let ring=LiveCloth.polygon(shape),b=Rect.bounding(points:ring)
                guard ring.count>=3,!b.isEmpty,ring.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { continue }
                segments += ring.count
                guard segments<=36_000 else { throw DirectionFailure("角色轮廓过密，超出精制原画测量上限。请保留大色面，减少碎细节。") }
                // Only the direct drawing protocol supplies these layers.
                // Do not let arbitrary imported gradients count as eye colour.
                let wash=part.inkIndex != nil && shape.paintStyle==nil && shape.styleLinks==nil &&
                    shape.pointColors==nil && shape.liquidMode == .normal &&
                    ((2...8).contains(shape.gradient?.stops?.count ?? 0) ||
                     (shape.gradient==nil && shape.opacity<1))
                painter.append(.init(slot:slot,layer:part.joint,owner:DirectorPartLayout.owners[part.joint] ?? part.joint,
                                     ring:ring,bounds:b,field:TonalField(shape),
                                     pad:(4...DirectorPortrait.currentPaint).contains(part.portrait?.paintRevision ?? 0) ? CheekPad(shape) : nil,
                                     authored:wash ? DirectorScenery.ProductionContour(shape) : nil))
            }
        }
        return painter
    }

    /// Fit one curved cel boundary on the face's existing support fill.
    /// Coordinates are in the renderer's path box, never the hair/head box.
    /// No skin-tone classifier, extra contour, or change to faceInk indices.
    static func finishFaceVolume(_ parts:[DirectorPart],look:DirectorBoard.OriginalLook,
                                 angle:DirectorBoard.ActorAngle? = nil,previous:[DirectorPart]? = nil) throws
        -> (parts:[DirectorPart],planes:Int) {
        try Task.checkCancellation()
        let unchanged=(parts:parts,planes:0)
        if let index=parts.firstIndex(where:{ $0.joint=="头" }),let portrait=parts[index].portrait,
           portrait.threeQuarter != nil || DirectorPortrait.ProfileEye(parts[index]) != nil {
            let face=parts[index]
            guard (angle == .back)==(portrait.view == .back),
                  previous?.contains(where:{ $0.joint=="头" && $0.art==face.art }) != true,
                  let lit=try portrait.relit(face,look:look) else { return unchanged }
            var result=parts
            result[index]=lit
            return (result,1)
        }
        guard angle != .back,look.key != .diffuse,let tint=DirectorCelPaint.rgb(look.shadow),
              let index=parts.firstIndex(where:{ $0.joint=="头" }) else { return unchanged }
        let head=parts[index],box=head.art.bounds
        guard previous?.contains(where:{ $0.joint=="头" && $0.art==head.art }) != true,
              let eyes=head.eyeGroups ?? head.profileEye.map({ [$0] }),
              head.withEyes(eyes).eyeGroups==eyes,let first=eyes.map(\.first).min() else { return unchanged }
        try DirectorPartLayout.check(parts)
        let painter=try artPainter(parts,angle:angle)
        guard visibleEyeCount(head,painter:painter)==eyes.count else { return unchanged }
        let sockets=eyes.compactMap { $0.boxes(in:head.art)?.eye }
        guard sockets.count==eyes.count else { return unchanged }
        let line=sockets.map(\.center).reduce(Vec2.zero,+)/Double(sockets.count)
        guard head.pivot.y-line.y>box.height*0.20 else { return unchanged }
        var reserved=Set<Int>()
        for lock in head.hair ?? [] {
            guard let slots=lock.slots(in:head.art) else { return unchanged }
            reserved.formUnion(slots)
        }
        // Require one unambiguous support for both sockets and the jaw.
        // If two large plates qualify we cannot tell which is the face.
        let candidates=painter.filter { plane in
            guard plane.layer=="头",plane.slot<first,!reserved.contains(plane.slot),
                  plane.bounds.width>=box.width*0.42,plane.bounds.height>=box.height*0.51,
                  sockets.allSatisfy({ plane.contains($0.center,includeEdge:false) }) else { return false }
            return [0.25,0.5,0.75].allSatisfy { plane.contains(line.lerp(head.pivot,$0),includeEdge:false) }
        }
        guard candidates.count==1,let surface=candidates.first,case .solid(_)? = surface.field else { return unchanged }
        let slot=surface.slot,b=surface.bounds,shape=head.art.shapes[slot]
        guard shape.strokeHex==nil,shape.ink==nil,shape.strokeWidth==0,shape.opacity==1,
              shape.liquidHollow != true,shape.bucketRole==nil,let rgb=DirectorCelPaint.rgb(shape.fillHex),
              b.width>=32,b.height>=36 else { return unchanged }
        func unit(_ p:Vec2) -> Vec2 { Vec2((p.x-b.minX)/b.width,(p.y-b.minY)/b.height) }
        let anchor=unit(line)
        let shift:Double=look.key == .upperLeft ? -0.105 : (look.key == .upperRight ? 0.105 : 0)
        let center=Vec2(0.5+(anchor.x-0.5)*0.35+shift,anchor.y-0.065)
        guard (0.2...0.8).contains(center.x),(0.12...0.56).contains(center.y) else { return unchanged }
        var clearance=0.0
        for eye in sockets {
            for x in [eye.minX,eye.maxX] {
                for y in [eye.minY,eye.maxY] {
                    clearance=max(clearance,unit(Vec2(x,y)).distance(to:center)+0.022)
                }
            }
        }
        // Clamp written as a ternary: the nested max/min form defeats the Swift 6.3 type checker.
        let shaded=(0..<3).map { i in
            let adjust: Int=(tint[i]-rgb[i])*14/100
            return rgb[i]+(adjust>10 ? 10 : (adjust < -28 ? -28 : adjust))
        }
        let delta=zip(rgb,shaded).map { $0.0-$0.1 }
        guard 21*delta[0]+72*delta[1]+7*delta[2]>=900 else { return unchanged }

        // Measure exposed base paint only. A tiny visible crescent behind a
        // scarf or bangs must not dictate a broad shadow across the drawing.
        let side=32
        var distances=Array(repeating:-1.0,count:side*side),visible=0
        for y in 0..<side {
            try Task.checkCancellation()
            for x in 0..<side {
                let q=Vec2((Double(x)+0.5)/Double(side),(Double(y)+0.5)/Double(side))
                let p=Vec2(b.minX+q.x*b.width,b.minY+q.y*b.height)
                guard let face=painter.last(where:{ $0.contains(p,includeEdge:false) }),
                      face.layer=="头",face.slot==slot else { continue }
                distances[y*side+x]=q.distance(to:center)
                visible+=1
            }
        }
        guard visible>=96 else { return unchanged }
        // Prefer about a quarter of the exposed base in shade. Keep the
        // transition below the eye line with a readable continuous arc.
        var edge:Double?,best=Int.max
        for step in 19...32 {
            let r=Double(step)/50
            guard r>=clearance else { continue }
            var dark=0,lower=0,high=0,run=0,longest=0
            for x in 0..<side {
                var crosses=false
                for y in 0..<side {
                    let i=y*side+x
                    guard distances[i]>=r else { continue }
                    let v=(Double(y)+0.5)/Double(side)
                    dark+=1
                    if v<anchor.y-0.04 { high+=1 }
                    if v>anchor.y+0.12 { lower+=1 }
                    if y>0,v>anchor.y,distances[i-side]>=0,distances[i-side]<r { crosses=true }
                }
                run=crosses ? run+1 : 0
                longest=max(longest,run)
            }
            guard longest>=4,dark>=16,dark*100>=visible*10,dark*100<=visible*36,
                  lower*4>=dark*3,high*12<=dark else { continue }
            let score=abs(dark*4-visible)
            if score<best { best=score;edge=r }
        }
        guard let edge else { return unchanged }
        var art=head.art
        let base=DirectorCelPaint.colour(rgb),tone=DirectorCelPaint.colour(shaded)
        art.shapes[slot].gradient=Gradient.ramp([(0,base),(0.88,base),(0.896,tone),(1,tone)],
                                                from:center,to:center,radius:edge/0.888)
        let next=head.withArt(art)
        guard next.eyeGroups==head.eyeGroups,next.profileEye==head.profileEye,
              next.hair==head.hair,next.frontMouths==head.frontMouths else { return unchanged }
        var result=parts
        result[index]=next
        let revised=try artPainter(result,angle:angle)
        guard visibleEyeCount(next,painter:revised)==eyes.count else { return unchanged }
        do { _=try torsoOrHeadProof(next,painter:revised) }
        catch is DirectionFailure { return unchanged }
        return (result,1)
    }

    /// Keep the source contour and every animation address. Upper edges
    /// have paint immediately below the curve in our y-down drawing space,
    /// independent of the path's start command and winding.
    private static func lidProfile(_ socket:ArtProbe,shape:VectorShape,painter:[ArtProbe],
                                   outerRight:Bool,width:Double,ink:String) -> InkProfile? {
        guard case .move(let first)? = shape.commands.first,shape.commands.last == .close,
              (4...40).contains(shape.commands.count) else { return nil }
        let box=socket.bounds
        let step=min(0.65,box.height*0.09)
        var pen=InkProfile(),cursor=first,span=0.0
        func stop(_ point:Vec2,_ command:Int) -> InkStop {
            let u=min(1.0,max(0.0,(point.x-box.minX)/box.width))
            let weight=0.28+0.72*(outerRight ? u : 1-u)
            return InkStop(command:command,width:width*weight,hex:ink,time:nil)
        }
        pen.stops=[stop(first,0)]
        for (index,command) in shape.commands.enumerated().dropFirst() {
            let end:Vec2
            var handles=[Vec2]()
            switch command {
            case .move: return nil
            case .line(let p): end=p
            case .quad(let c,let p): end=p;handles=[c]
            case .cubic(let a,let b,let p): end=p;handles=[a,b]
            case .close: end=first
            }
            if command != .close { pen.stops.append(stop(end,index)) }
            let points=[cursor]+handles+[end]
            let upper=abs(end.x-cursor.x)>0.1 && [0.2,0.5,0.8].allSatisfy { t in
                var row=points
                while row.count>1 {
                    row=zip(row,row.dropFirst()).map { $0.0.lerp($0.1,t) }
                }
                let inside=row[0]+Vec2(0,step),outside=row[0]-Vec2(0,step)
                guard socket.contains(inside,includeEdge:false),!socket.contains(outside),
                      let visible=painter.last(where:{ $0.contains(inside) }),
                      visible.layer==socket.layer,visible.slot==socket.slot,
                      let skin=painter.last(where:{ $0.contains(outside) }),
                      skin.layer==socket.layer,skin.slot<socket.slot else { return false }
                return true
            }
            if upper { span += abs(end.x-cursor.x) }
            else { pen.hiddenEdges.append(index) }
            cursor=end
        }
        guard span>=box.width*0.48,span<=box.width*1.05 else { return nil }
        return pen
    }

    /// Only an explicitly rigged, visible light socket with a separate
    /// dark iris qualifies. Preserve existing line work and elaborate eyes.
    /// Both eyes of a frontal pair must qualify before modifying either.
    static func finishPortrait(_ parts:[DirectorPart],look:DirectorBoard.OriginalLook,
                               angle:DirectorBoard.ActorAngle? = nil,previous:[DirectorPart]? = nil) throws
        -> (parts:[DirectorPart],eyes:Int) {
        try Task.checkCancellation()
        let unchanged=(parts:parts,eyes:0)
        guard angle != .back,let index=parts.firstIndex(where:{ $0.joint=="头" }),
              previous?.contains(where:{ $0.joint=="头" && $0.art==parts[index].art }) != true,
              let shade=DirectorCelPaint.rgb(look.shadow) else { return unchanged }
        let head=parts[index]
        guard let eyes=head.eyeGroups ?? head.profileEye.map({ [$0] }),
              head.withEyes(eyes).eyeGroups==eyes else { return unchanged }
        try DirectorPartLayout.check(parts)
        let painter=try artPainter(parts,angle:angle)
        var art=head.art
        for group in eyes {
            try Task.checkCancellation()
            let slot=group.first
            guard (2...4).contains(group.eye),group.pupil==0 || group.eye==1+group.pupil,
                  let range=group.range(in:art),let boxes=group.boxes(in:art),
                  range.allSatisfy({ i in
                      let s=art.shapes[i]
                      return s.ink==nil && s.strokeHex==nil && s.strokeWidth==0 && s.gradient==nil &&
                          s.opacity==1 && s.paintStyle==nil && s.styleLinks==nil && s.liquidMode == .normal &&
                          s.liquidHollow != true && s.pointColors==nil && s.bucketRole==nil
                  }),
                  let socket=painter.first(where:{ $0.layer=="头" && $0.slot==slot }),
                  let iris=painter.first(where:{ $0.layer=="头" && $0.slot==slot+1 }),
                  let white=DirectorCelPaint.rgb(art.shapes[slot].fillHex),
                  let dark=DirectorCelPaint.rgb(art.shapes[slot+1].fillHex) else { return unchanged }
            let b=socket.bounds
            let diff=zip(white,dark).map { $0.0-$0.1 }
            let gap=group.clearance(in:art,eye:boxes.eye,brow:boxes.brow)
            guard b.width>=8,b.height>=4,b.width>=b.height*0.85,gap>=1.5,
                  21*diff[0]+72*diff[1]+7*diff[2]>=5600,
                  socket.contains(iris.bounds.center,includeEdge:false),iris.bounds.width<=b.width*0.72,
                  iris.bounds.height<=b.height*1.05,
                  visibleEyePaint(slot..<(slot+1),in:b,painter:painter)>=8,
                  visibleEyePaint((slot+1)..<(slot+2),in:iris.bounds,painter:painter)>=6 else { return unchanged }
            let tint=DirectorCelPaint.colour((0..<3).map { (dark[$0]*4+shade[$0])/5 })
            // Give the lid the same pen family as the contour, bounded by
            // the actual socket and brow clearance on this view.
            let nib=look.style?.contourScale ?? 1
            let width=min(1.25*nib,b.width*0.075*nib,b.height*min(0.18,0.16*nib),gap*0.32)
            let outerRight:Bool
            if eyes.count==2,let other=eyes.first(where:{ $0.first != slot })?.boxes(in:art) {
                outerRight=b.center.x>other.eye.center.x
            } else {
                // In a profile the temple is towards the back of the skull.
                let offset=b.center.x-head.art.bounds.center.x
                guard abs(offset)>head.art.bounds.width*0.04 else { return unchanged }
                outerRight=offset<0
            }
            guard let line=lidProfile(socket,shape:art.shapes[slot],painter:painter,
                                      outerRight:outerRight,width:width,ink:tint) else { return unchanged }
            // Zero base width keeps the rig and gaze boxes identical.
            // Every live width belongs to the editable pressure stops.
            art.shapes[slot].strokeHex=tint
            art.shapes[slot].ink=line
            if look.key != .diffuse {
                let base=DirectorCelPaint.colour(white)
                let shadow=DirectorCelPaint.colour((0..<3).map { (white[$0]*84+shade[$0]*16)/100 })
                let tilt:Double
                switch look.key {
                case .upperLeft: tilt=0.08
                case .upperRight: tilt = -0.08
                default: tilt=0
                }
                art.shapes[slot].gradient=Gradient(stops:[
                    .init(offset:0,hex:base),.init(offset:0.752,hex:base),
                    .init(offset:0.768,hex:shadow),.init(offset:1,hex:shadow)
                ],start:Vec2(0.5-tilt,1),end:Vec2(0.5+tilt,0))
            }
        }
        try art.validateInk()
        let finished=head.withArt(art)
        guard finished.eyeGroups==head.eyeGroups,finished.profileEye==head.profileEye,
              finished.frontMouths==head.frontMouths,finished.hair==head.hair else { return unchanged }
        var result=parts
        result[index]=finished
        return (result,eyes.count)
    }

    private static func motionShade(_ kind:MotionShade.Kind,_ look:DirectorBoard.OriginalLook) -> MotionShade? {
        switch look.key {
        case .upperLeft: return MotionShade(kind:kind,side:1)
        case .upperRight: return MotionShade(kind:kind,side:-1)
        case .overhead: return MotionShade(kind:kind,side:0)
        case .diffuse: return nil
        }
    }

    /// Shape-local accents follow the original point keys through blinks,
    /// speaking-eye extraction and lock motion. No new path addresses.
    static func finishHighlights(_ parts:[DirectorPart],look:DirectorBoard.OriginalLook,
                                 angle:DirectorBoard.ActorAngle?,previous:[DirectorPart]?,
                                 freshLids:Int) throws -> (parts:[DirectorPart],glints:Int,bands:Int) {
        let unchanged=(parts:parts,glints:0,bands:0)
        guard look.key != .diffuse,let index=parts.firstIndex(where:{ $0.joint=="头" }),
              let light=DirectorCelPaint.rgb(look.light) else { return unchanged }
        let head=parts[index]
        guard previous?.contains(where:{ $0.joint=="头" && $0.art==head.art }) != true,
              freshLids>0 || head.hair != nil else { return unchanged }
        let painter=try artPainter(parts,angle:angle)
        var art=head.art,glints=0,bands=0
        func exposed(_ slot:Int,_ p:Vec2) -> Bool {
            guard let top=painter.last(where:{ $0.contains(p,includeEdge:false) }) else { return false }
            return top.layer=="头" && top.slot==slot
        }
        func plain(_ slot:Int) -> ArtProbe? {
            let s=head.art.shapes[slot]
            guard s.gradient==nil,s.strokeHex==nil,s.ink==nil,s.strokeWidth==0,s.opacity==1,
                  s.liquidHollow != true,s.bucketRole==nil,
                  let surface=painter.first(where:{ $0.layer=="头" && $0.slot==slot }),
                  case .solid(_)? = surface.field else { return nil }
            return surface
        }
        // One moving contour only. A second pupil contour could already
        // be a hand-painted reflection. Require both eyes or leave both.
        if angle != .back,let groups=head.eyeGroups ?? head.profileEye.map({ [$0] }),
           freshLids==groups.count,freshLids>0 {
            var accents=[(Int,Gradient)]()
            let cx:Double=look.key == .upperLeft ? 0.34 : (look.key == .upperRight ? 0.66 : 0.5)
            let center=Vec2(cx,0.33)
            for eye in groups {
                try Task.checkCancellation()
                let slot=eye.first+1
                guard eye.eye==2,eye.pupil==1,eye.range(in:art) != nil,
                      art.shapes[eye.first].ink != nil,let iris=plain(slot),
                      let color=DirectorCelPaint.rgb(art.shapes[slot].fillHex) else { break }
                let b=iris.bounds,short=min(b.width,b.height),long=max(b.width,b.height)
                guard short>=4,short/long>=0.60 else { break }
                let centerPoint=Vec2(b.minX+cx*b.width,b.minY+center.y*b.height)
                let radius:Double
                switch look.style {
                case .comic: radius=0.105
                case .ink: radius=0.12
                default: radius=0.155
                }
                guard exposed(slot,centerPoint),(0..<16).allSatisfy({ i in
                    let a=Double(i)*Double.pi/8
                    return exposed(slot,centerPoint+Vec2(cos(a)*b.width,sin(a)*b.height)*radius)
                }) else { break }
                let tint=(0..<3).map { (light[$0]*4+255)/5 }
                let shift=zip(tint,color).map { $0.0-$0.1 }
                guard 21*shift[0]+72*shift[1]+7*shift[2]>=7000 else { break }
                let gleam=DirectorCelPaint.colour(tint),base=DirectorCelPaint.colour(color)
                let fill=Gradient.ramp([(0,gleam),(0.78,gleam),(0.80,base),(1,base)],
                                       from:center,to:center,radius:radius)
                // Count the actual exposed pigment again without the glint.
                var check=art.shapes[slot]
                check.gradient=fill
                guard let field=TonalField(check),let pigment=Pigment(base),
                      let pos=painter.firstIndex(where:{ $0.layer=="头" && $0.slot==slot }) else { break }
                var painted=painter
                painted[pos]=ArtProbe(slot:slot,layer:"头",owner:"头",ring:iris.ring,bounds:b,field:field)
                guard visibleEyePaint(slot..<(slot+1),in:b,painter:painted,matching:pigment)>=8 else { break }
                accents.append((slot,fill))
            }
            if accents.count==groups.count {
                for (slot,fill) in accents { art.shapes[slot].gradient=fill }
                glints=accents.count
            }
        }
        // Single paths receive a band on the body. In a layered lock
        // concentrate the shine on an existing inset ribbon, never the
        // whole underpainting or a separate dark line.
        for lock in head.hair ?? [] {
            try Task.checkCancellation()
            guard let slots=lock.slots(in:art),let baseSlot=slots.first,
                  let body=plain(baseSlot),case .solid(let pigment)? = body.field else { continue }
            let slot:Int
            if lock.count==1 { slot=baseSlot }
            else {
                guard slots.allSatisfy({ plain($0) != nil }) else { continue }
                let ribbons=slots.dropFirst().filter { i in
                    guard let strip=plain(i),case .solid(let paint)? = strip.field else { return false }
                    let dr=paint.r-pigment.r,dg=paint.g-pigment.g,db=paint.b-pigment.b
                    guard 21*dr+72*dg+7*db>=1800,max(dr,dg,db)-min(dr,dg,db)<=68 else { return false }
                    guard strip.ring.count<=512,body.ring.count<=512 else { return false }
                    let flow=lock.tip-lock.root
                    let along=strip.ring.map { ($0-lock.root).dot(flow)/flow.dot(flow) }
                    guard let lo=along.min(),let hi=along.max(),hi-lo>=0.30,lo>=(-0.05),hi<=1.05,
                          strip.ring.allSatisfy({ body.contains($0) }) else { return false }
                    let area=DirectorIdentityAnchor.area(art.shapes[i])
                    return area>=10 && area<=DirectorIdentityAnchor.area(art.shapes[baseSlot])*0.45
                }
                guard ribbons.count==1,let only=ribbons.first else { continue }
                slot=only
            }
            guard let surface=plain(slot),let rgb=DirectorCelPaint.rgb(art.shapes[slot].fillHex) else { continue }
            let b=surface.bounds,flow=(lock.tip-lock.root).normalized
            let side:Double=look.key == .upperLeft ? -1 : (look.key == .upperRight ? 1 : 0)
            let axis=Vec2(flow.x*b.width,flow.y*b.height).normalized
            let start=Vec2(0.5,0.5)-axis*0.5
            let target=0.36+0.09*side*flow.x
            let layered=slot != baseSlot
            // Project the same root-to-tip landmark into the highlight's
            // own path box. An inset starting halfway down a lock must
            // not reset the light's origin to its own upper edge.
            let peak=lock.root.lerp(lock.tip,target)
            let local=Vec2((peak.x-b.minX)/b.width,(peak.y-b.minY)/b.height)
            let center=layered ? (local-start).dot(axis) : target
            let half=layered ? 0.085 : 0.065
            let low=center-half,high=center+half
            guard low>0.02,high<0.98 else { continue }
            var seen=0,total=0,bright=0,before=0,after=0,inside=0
            for y in 0..<24 {
                try Task.checkCancellation()
                for x in 0..<16 {
                    let q=Vec2((Double(x)+0.5)/16,(Double(y)+0.5)/24)
                    let p=Vec2(b.minX+q.x*b.width,b.minY+q.y*b.height)
                    guard surface.contains(p,includeEdge:false) else { continue }
                    total+=1
                    if layered,body.contains(p,includeEdge:false) { inside+=1 }
                    guard exposed(slot,p) else { continue }
                    seen+=1
                    let t=(q-start).dot(axis)
                    if t<low-0.008 { before+=1 }
                    if t>high+0.008 { after+=1 }
                    if t>low+0.008 && t<high-0.008 { bright+=1 }
                }
            }
            guard seen>=48,seen*2>=total,bright>=6,bright*4<=seen,before>=8,after>=12,
                  !layered || inside==total else { continue }
            let gain:Int
            switch look.style {
            case .anime: gain=layered ? 24 : 33
            case .ink: gain=layered ? 12 : 16
            default: gain=layered ? 19 : 26
            }
            let lifted=(0..<3).map { c in rgb[c]+min(52,max(0,(light[c]-rgb[c])*gain/100)) }
            let shift=zip(lifted,rgb).map { $0.0-$0.1 }
            guard 21*shift[0]+72*shift[1]+7*shift[2]>=1400 else { continue }
            let base=DirectorCelPaint.colour(rgb),tone=DirectorCelPaint.colour(lifted)
            art.shapes[slot].gradient=Gradient.ramp([(0,base),(low-0.008,base),(low+0.008,tone),
                (high-0.008,tone),(high+0.008,base),(1,base)],from:start,to:start+axis)
            art.shapes[slot].motionShade=motionShade(.strand,look)
            bands+=1
        }
        guard glints+bands>0 else { return unchanged }
        let next=head.withArt(art)
        guard next.eyeGroups==head.eyeGroups,next.profileEye==head.profileEye,
              next.hair==head.hair,next.frontMouths==head.frontMouths else { return unchanged }
        var result=parts
        result[index]=next
        return (result,glints,bands)
    }

    /// An edge is addressed by its existing destination command. Classify
    /// it on the dressed plate, but store widths on the original anchors
    /// so skinning, cloth simulation and the artist's edits still drive it.
    private struct DrawingEdge {
        let command:Int
        let length:Double
        let width:Double
        let start:Vec2
        let end:Vec2
        let depths:[Double]
        let substrate:Int?
        let entrance:Vec2
        let exit:Vec2
        var fold:Bool { !depths.isEmpty }
    }

    private struct DrawingFold {
        let edges:[DrawingEdge]
        let length:Double
        let narrowStart:Bool
        let midpoint:Vec2
        let towardRoot:Vec2
    }

    private static func lineEdge(_ command:Int,path:[Vec2],surface:ArtProbe,painter:[ArtProbe],
                                 key:Vec2,fabric:Bool,weight:Double) -> DrawingEdge? {
        let length=zip(path,path.dropFirst()).reduce(0.0) { $0+$1.0.distance(to:$1.1) }
        guard length>=3,length<=600 else { return nil }
        let cloth=fabric && length>=4
        let steps=min(15,max(3,Int(ceil(length/9))))
        var shadow=0.0,folds=0,rims=0,side=0
        let probe=max(0.48,min(1.25,weight*0.72))
        var depths=[Double](),substrate:Int?
        var entrance=Vec2.zero,exit=Vec2.zero
        for j in 0..<steps {
            let t=(Double(j)+0.5)/Double(steps)
            var row=path
            while row.count>2 { row=zip(row,row.dropFirst()).map { $0.0.lerp($0.1,t) } }
            let p=row[0].lerp(row[1],t),tangent=row[1]-row[0]
            guard tangent.length>0.01 else { return nil }
            if j==0 { entrance=tangent.normalized }
            if j==steps-1 { exit=tangent.normalized }
            let normal=tangent.normalized.perpendicular
            var offset=probe
            var left=surface.contains(p+normal*offset,includeEdge:false)
            var right=surface.contains(p-normal*offset,includeEdge:false)
            // A taper can be narrower than the outer pen near its tip.
            if cloth,!left,!right {
                offset=length<14 ? 0.12 : 0.22
                left=surface.contains(p+normal*offset,includeEdge:false)
                right=surface.contains(p-normal*offset,includeEdge:false)
            }
            let sign=left ? -1 : 1
            guard left != right,side==0 || side==sign else { return nil }
            side=sign
            let out=normal*Double(sign)
            let inner=p-out*offset,outer=p+out*offset
            guard let front=painter.last(where:{ $0.contains(inner) }),
                  front.layer==surface.layer,front.slot==surface.slot else { return nil }
            if let back=painter.last(where:{ $0.contains(outer) }) {
                // Model just one boundary of an elongated, darker facet
                // painted over the same cloth. No lines at bone joins,
                // across different layers, or around printed insignia.
                guard cloth,back.layer==surface.layer,back.slot<surface.slot,
                      let a=surface.field?.at(inner,in:surface.bounds),
                      let b=back.field?.at(outer,in:back.bounds),a.distinguishesPlane(b),
                      21*(b.r-a.r)+72*(b.g-a.g)+7*(b.b-a.b)>0,
                      substrate==nil || substrate==back.slot,
                      !surface.contains(p-out*26) else { return nil }
                substrate=back.slot
                // The width limit applies to the whole crease, not the
                // individual Bézier command chosen by the artist.
                var lo=offset,hi=26.0
                for _ in 0..<8 {
                    let mid=(lo+hi)*0.5
                    if surface.contains(p-out*mid) { lo=mid } else { hi=mid }
                }
                depths.append(lo)
                folds += 1
            } else {
                // A very narrow gap is usually a joint seam or an opening
                // between overlapping cutouts. Leave it free of extra ink.
                guard offset==probe,!painter.contains(where:{ $0.contains(p+out*(probe*2.1)) }) else { return nil }
                rims += 1
                shadow += out.dot(key)
            }
        }
        guard folds==steps || rims==steps else { return nil }
        let width=folds>0 ? weight*0.52 : weight*(1+0.30*shadow/Double(steps))
        return DrawingEdge(command:command,length:length,width:width,start:path[0],end:path[path.count-1],
                           depths:depths,substrate:substrate,entrance:entrance,exit:exit)
    }

    /// A single pleat can cross the closing edge or be authored as several
    /// short curves. Never jump across unverified paint or a sharp corner.
    private static func strongestFold(_ edges:[DrawingEdge],last:Int) -> DrawingFold? {
        let byIndex=Dictionary(uniqueKeysWithValues:edges.map { ($0.command,$0) })
        func joins(_ a:DrawingEdge,_ b:DrawingEdge) -> Bool {
            a.substrate==b.substrate && a.end==b.start && a.exit.dot(b.entrance)>=0.88
        }
        var best:DrawingFold?
        for first in edges {
            if let prior=byIndex[first.command==1 ? last : first.command-1],joins(prior,first) { continue }
            var run=[first],end=first
            while let next=byIndex[end.command==last ? 1 : end.command+1],next.command != first.command,
                  joins(end,next) {
                run.append(next)
                end=next
            }
            let length=run.reduce(0.0) { $0+$1.length }
            let span=end.end-first.start
            guard length>=14,length<=600,span.length>=length*0.72 else { continue }
            let depths=run.flatMap(\.depths)
            guard let firstWidth=depths.first,let lastWidth=depths.last,
                  min(firstWidth,lastWidth)*1.25<=max(firstWidth,lastWidth),
                  depths.allSatisfy({ $0<=length*0.40 }) else { continue }
            // Permit sampling noise, but do not connect opposing tapers.
            let ordered=firstWidth<lastWidth ? depths : Array(depths.reversed())
            var widest=0.0
            guard ordered.allSatisfy({ value in
                widest=max(widest,value)
                return value+max(0.45,widest*0.16)>=widest
            }) else { continue }
            let middle=first.start.lerp(end.end,0.5)
            if let prior=best {
                let b=prior.midpoint
                if length<prior.length || (length==prior.length &&
                    (middle.y>b.y || (middle.y==b.y && middle.x>=b.x))) { continue }
            }
            best=DrawingFold(edges:run,length:length,narrowStart:firstWidth<lastWidth,
                             midpoint:middle,towardRoot:firstWidth<lastWidth ? span : span * -1)
        }
        return best
    }

    private static func bodyPen(_ shape:VectorShape,surface:ArtProbe,painter:[ArtProbe],key:Vec2,
                                fabric:Bool,weight:Double,ink:String,style:DirectorBoard.OriginalLook.Style?)
        -> (pen:InkProfile,rims:Int,crease:DrawingFold?)? {
        guard case .move(let first)? = shape.commands.first,shape.commands.last == .close,
              (4...64).contains(shape.commands.count) else { return nil }
        var edges=[DrawingEdge](),folds=[DrawingEdge](),cursor=first
        for (i,command) in shape.commands.enumerated().dropFirst() {
            let path:[Vec2]
            switch command {
            case .move: return nil
            case .line(let p): path=[cursor,p]
            case .quad(let c,let p): path=[cursor,c,p]
            case .cubic(let c,let d,let p): path=[cursor,c,d,p]
            case .close: path=[cursor,first]
            }
            cursor=path[path.count-1]
            // Never extend a sole below the authored floor.
            if surface.owner.hasSuffix("腿"),path.contains(where:{ $0.y >= -2 }) { continue }
            guard let edge=lineEdge(i,path:path,surface:surface,painter:painter,key:key,
                                    fabric:fabric,weight:weight) else { continue }
            if edge.fold { folds.append(edge) } else { edges.append(edge) }
        }
        let rims=edges.count,last=shape.commands.count-1
        let crease=strongestFold(folds,last:last)
        if let crease { edges+=crease.edges }
        guard !edges.isEmpty else { return nil }
        let indices=Set(edges.map(\.command))
        var pen=InkProfile(),widths=[Int:Double](),distance=0.0
        pen.hiddenEdges=(1...last).filter { !indices.contains($0) }
        for edge in edges {
            let a=edge.command-1,b=edge.command==last ? 0 : edge.command
            let joinsLeft=indices.contains(a==0 ? last : a)
            let joinsRight=indices.contains(edge.command==last ? 1 : edge.command+1)
            // A loose fold tapers down its length. Adjacent outer edges
            // share the same width at a common anchor without a seam.
            var start=joinsLeft ? 1.0 : 0.60,end=joinsRight ? 1.0 : 0.60
            if style == .ink && !edge.fold {
                // A slanted brush leaves a thin stroke along its nib and
                // opens across it. Sample both tangents, including curves.
                // Absolute projection keeps winding out of the pressure.
                func nib(_ tangent:Vec2,_ joined:Bool) -> Double {
                    let across=abs(tangent.dot(Vec2(0.60,0.80)))
                    return (0.38+0.88*across)*(joined ? 1 : 0.28)
                }
                start=nib(edge.entrance,joinsLeft)
                end=nib(edge.exit,joinsRight)
            }
            if edge.fold,let crease {
                func pressure(_ offset:Double) -> Double {
                    let t=min(1,offset/crease.length)
                    if t==0 { return crease.narrowStart ? 0.12 : 1 }
                    if t==1 { return crease.narrowStart ? 1 : 0.12 }
                    return 0.12+0.88*(crease.narrowStart ? t : 1-t)
                }
                start=pressure(distance)
                distance+=edge.length
                end=pressure(distance)
            }
            widths[a]=max(widths[a] ?? 0,edge.width*start)
            widths[b]=max(widths[b] ?? 0,edge.width*end)
        }
        pen.stops=widths.keys.sorted().map { InkStop(command:$0,width:widths[$0] ?? 0,hex:ink,time:nil) }
        return (pen,rims,crease)
    }

    /// A narrow plane on the side of each finger turns away from the
    /// scene light. Project the light into the tapered pad's own bounds.
    /// The colour break follows its changing path through a curl.
    private static func shadeDigits(_ arm:DirectorPart,head:DirectorPortrait?,art:inout VectorArt,
                                    key:Vec2,shadow:[Int]) -> Bool {
        guard key != .zero,let fingers=arm.fingers,let head,let skin=DirectorCelPaint.rgb(head.skin),
              DirectorFigure.foldedHand(arm,head:head) != nil else { return false }
        // Keep the warm local shadow of the thumb even under cool sky
        // fill. A small share of the scene tint ties it to the costume.
        guard let warm=DirectorCelPaint.rgb(arm.art.shapes[fingers[0].first+1].fillHex) else { return false }
        let fill:Int,ambient:Int
        switch head.style {
        case .comic: fill=4; ambient=13
        case .ink: fill=34; ambient=4
        default: fill=20; ambient=5
        }
        let tone=DirectorCelPaint.colour((0..<3).map { c -> Int in
            let local=skin[c]*fill+warm[c]*(100-fill-ambient)
            return (local+shadow[c]*ambient)/100
        })
        let pads=fingers.enumerated().map { i,finger in finger.first+(i==0 ? 2 : 1) }
        // A repainted glove or a custom finish keeps the artist's colour.
        guard pads.allSatisfy({ slot in
            let shape=art.shapes[slot]
            return DirectorCelPaint.rgb(shape.fillHex)==skin && shape.gradient==nil && shape.paintStyle==nil &&
                   shape.pointColors==nil && shape.styleLinks==nil && shape.opacity==1 && shape.ink==nil && shape.strokeHex==nil
        }) else { return false }
        for (finger,slot) in zip(fingers,pads) {
            let shape=art.shapes[slot],box=Rect.bounding(points:LiveCloth.polygon(shape))
            let along=(finger.tip-finger.base).normalized
            let across=along.perpendicular
            let facing=across.dot(key)
            let plane=key.x==0 ? key : across*facing+along*(0.15*along.dot(key))
            let axis=Vec2(plane.x*box.width,plane.y*box.height).normalized
            let start=Vec2(0.5,0.5)-axis*0.5
            let edge=slot==pads.first ? 0.79 : key.x==0 ? 0.73 : 0.67
            let base=shape.fillHex
            art.shapes[slot].gradient=Gradient.ramp([(0,base),(edge-0.008,base),(edge+0.008,tone),(1,tone)],
                                                    from:start,to:start+axis)
        }
        return true
    }

    static func finishLinework(_ parts:[DirectorPart],look:DirectorBoard.OriginalLook,
                               angle:DirectorBoard.ActorAngle? = nil,previous:[DirectorPart]? = nil,
                               protectContact:Bool = false) throws -> (parts:[DirectorPart],rims:Int,folds:Int) {
        try Task.checkCancellation()
        try DirectorPartLayout.check(parts)
        try look.checked()
        let key:Vec2
        switch look.key {
        case .upperLeft: key=Vec2(0.65,0.76)
        case .upperRight: key=Vec2(-0.65,0.76)
        case .overhead: key=Vec2(0,1)
        case .diffuse: key = .zero
        }
        let painter=try artPainter(parts,angle:angle)
        let height=VectorArt(shapes:parts.flatMap { $0.art.shapes }).bounds.height
        let scale=min(1.8,max(0.9,height/310))
        let shadow=DirectorCelPaint.rgb(look.shadow) ?? [0,0,0]
        var result=parts,rims=0,folds=0
        for (i,part) in parts.enumerated() {
            let label=part.joint,owner=DirectorPartLayout.owners[part.joint] ?? part.joint
            if protectContact && ["近臂","远臂","躯干"].contains(owner) { continue }
            if previous?.contains(where:{ $0.joint==label && $0.art==part.art })==true { continue }
            let costume=DirectorWardrobe.layers.contains(label)
            if costume,Set(part.art.shapes.map { $0.fillHex.uppercased() }).count<=1 { continue }
            var art=part.art,protected=Set<Int>(),digits=Set<Int>()
            for group in part.eyeGroups ?? part.profileEye.map({ [$0] }) ?? [] {
                if let range=group.range(in:art) { protected.formUnion(range) }
            }
            for finger in part.fingers ?? [] {
                if let range=finger.slots(in:art) {
                    protected.formUnion(range.dropFirst())
                    digits.insert(finger.first)
                }
            }
            // Never build another coat of ink on resume or overwrite a
            // hand-authored pen. The separate portrait pass owns eye ink.
            guard !art.shapes.indices.contains(where:{ !protected.contains($0) &&
                (art.shapes[$0].ink != nil || art.shapes[$0].strokeHex != nil)
            }) else { continue }
            let fabric=costume || label=="躯干"
            let layer=painter.filter { $0.layer==label }
            let area=art.bounds.width*art.bounds.height
            var strokes=0,creases=0
            for surface in layer where !protected.contains(surface.slot) {
                try Task.checkCancellation()
                let s=surface.slot,shape=art.shapes[s],finger=digits.contains(s)
                let box=surface.bounds
                guard surface.field != nil,shape.opacity==1,shape.strokeWidth==0,
                      shape.liquidHollow != true,shape.bucketRole==nil,
                      let rgb=DirectorCelPaint.rgb(shape.fillHex),
                      finger || box.width*box.height>=area*(label=="头" ? 0.11 : 0.025) else { continue }
                // Footstep registration requires an absent strokeHex. Use
                // the native default pen there, retaining zero source padding.
                let leg=label=="近腿" || label=="远腿"
                let style=finger ? nil : look.style
                let pigment:[Int]
                switch style {
                case .anime: pigment=(0..<3).map { (rgb[$0]*42+shadow[$0]*38)/100 }
                case .comic: pigment=shadow.map { $0*2/5 }
                case .ink: pigment=(0..<3).map { (rgb[$0]*12+shadow[$0]*65)/100 }
                case nil: pigment=(0..<3).map { (rgb[$0]*24+shadow[$0]*42)/100 }
                }
                let color=leg ? "#202531" : DirectorCelPaint.colour(pigment)
                let contour=min(style == .comic ? 2.25 : 1.8,scale*(style?.contourScale ?? 1))
                let weight=finger ? min(0.76,scale*0.48) : contour
                let nearby=painter.filter {
                    $0.bounds.maxX>=box.minX-3 && $0.bounds.minX<=box.maxX+3 &&
                        $0.bounds.maxY>=box.minY-3 && $0.bounds.minY<=box.maxY+3
                }
                guard let plan=bodyPen(shape,surface:surface,painter:nearby,key:key,
                                       fabric:fabric,weight:weight,ink:color,style:style) else { continue }
                if !leg { art.shapes[s].strokeHex=color }
                art.shapes[s].ink=plan.pen
                strokes += plan.rims
                if let crease=plan.crease {
                    creases+=1
                    // Deepen only the wide end of a proven interior fold.
                    // Winding never determines the direction of tension.
                    guard key != .zero,plan.rims==0,shape.gradient==nil,
                          crease.towardRoot.length>=crease.length*0.82 else { continue }
                    let vector=crease.towardRoot
                    let axis=Vec2(vector.x*box.width,vector.y*box.height).normalized
                    let start=Vec2(0.5,0.5)-axis*0.5
                    let dark=(0..<3).map { c in rgb[c]-min(32,max(0,(rgb[c]-shadow[c])/3)) }
                    let diff=zip(rgb,dark).map { $0.0-$0.1 }
                    guard 21*diff[0]+72*diff[1]+7*diff[2]>=1000 else { continue }
                    let base=DirectorCelPaint.colour(rgb),tone=DirectorCelPaint.colour(dark)
                    art.shapes[s].gradient=Gradient.ramp([(0,base),(0.682,base),(0.698,tone),(1,tone)],
                                                       from:start,to:start+axis)
                    if label=="披风" || label=="裙摆" {
                        art.shapes[s].motionShade=motionShade(.crease,look)
                    }
                }
            }
            let shaded = !digits.isEmpty && shadeDigits(part,head:parts.first(where:{ $0.joint=="头" })?.portrait,
                                                        art:&art,key:key,shadow:shadow)
            guard strokes+creases>0 || shaded else { continue }
            try art.validateInk()
            let next=part.withArt(art)
            guard next.fingers==part.fingers,next.hair==part.hair,next.eyeGroups==part.eyeGroups,
                  next.profileEye==part.profileEye,next.frontMouths==part.frontMouths else { continue }
            result[i]=next
            rims += strokes
            folds += creases
        }
        return (result,rims,folds)
    }

    /// Work on the neutral, dressed plate. The added tone travels with the
    /// shape, just like authored cel ink. This is not per-frame relighting.
    static func finishMaterials(_ parts:[DirectorPart],look:DirectorBoard.OriginalLook,
                                angle:DirectorBoard.ActorAngle? = nil,previous:[DirectorPart]? = nil) throws -> (parts:[DirectorPart],count:Int) {
        try Task.checkCancellation()
        try look.checked()
        let key:Vec2
        switch look.key {
        case .upperLeft: key=Vec2(0.65,0.76)
        case .upperRight: key=Vec2(-0.65,0.76)
        case .overhead: key=Vec2(0,1)
        case .diffuse: return (parts,0)
        }
        try DirectorPartLayout.check(parts)
        // A retake can expose previously hidden details. Keep those
        // unchanged layers intact unless their drawing itself changed.
        let eligible=parts.indices.filter { i in
            let part=parts[i]
            return DirectorPartLayout.owners[part.joint] != nil &&
                previous?.contains(where:{ $0.joint==part.joint && $0.art==part.art }) != true &&
                part.art.shapes.allSatisfy { $0.gradient == nil }
        }
        guard !eligible.isEmpty else { return (parts,0) }
        let painter=try artPainter(parts,angle:angle)
        var result=parts,count=0
        for i in eligible {
            let part=parts[i],label=part.joint,box=part.art.bounds
            // Never change the core rig, mouth/eye/finger art, authored cel
            // layers, or single-swatch clothing eligible for episode recolour.
            guard !box.isEmpty,!DirectorWardrobe.layers.contains(label) ||
                    Set(part.art.shapes.map { $0.fillHex.uppercased() }).count>1 else { continue }
            let hair=label=="前发" || label=="后发"
            let glint=label=="耳饰" || label=="头饰"
            let light=hair || glint
            guard let tint=DirectorCelPaint.rgb(light ? look.light : look.shadow) else { continue }

            // Count exposed paint only. A full-size underdrawing covered
            // except for a sliver is a poor place for a new highlight.
            let side=20
            var hits=Array(repeating:[Vec2](),count:part.art.shapes.count)
            for y in 0..<side {
                try Task.checkCancellation()
                for x in 0..<side {
                    let p=Vec2(box.minX+box.width*(Double(x)+0.5)/Double(side),
                               box.minY+box.height*(Double(y)+0.5)/Double(side))
                    guard let front=painter.last(where:{ $0.contains(p) }),front.layer==label,
                          case .solid(_)? = front.field else { continue }
                    hits[front.slot].append(p)
                }
            }
            guard let slot=hits.indices.max(by:{ hits[$0].count<hits[$1].count }),
                  hits[slot].count>=60,
                  let surface=painter.first(where:{ $0.layer==label && $0.slot==slot }) else { continue }
            var art=part.art
            let shape=art.shapes[slot],b=surface.bounds
            guard shape.strokeHex==nil,shape.ink==nil,shape.opacity==1,
                  shape.liquidHollow != true,shape.bucketRole==nil,
                  let rgb=DirectorCelPaint.rgb(shape.fillHex) else { continue }
            let swatch=DirectorCelPaint.colour(rgb)
            // Keep the local pigment dominant. Cap the channel shift so even
            // a saturated show palette cannot turn a costume into a new one.
            let weight=glint ? 38 : (hair ? 23 : 18)
            let second=(0..<3).map { c -> Int in
                let v=rgb[c]
                let mix=(tint[c]-v)*weight/100
                let lift=light ? (255-v)/18 : -v/10
                return v+min(60,max(-48,mix+lift))
            }
            let delta=zip(second,rgb).map { $0.0-$0.1 }
            let contrast=21*delta[0]+72*delta[1]+7*delta[2]
            guard (light ? contrast : -contrast)>=1300 else { continue }

            // The shader projects in normalized shape coordinates. Compensate
            // for aspect ratio so a long sleeve and square collar share a key.
            let axis=Vec2(key.x*b.width,key.y*b.height).normalized * (light ? -1.0 : 1.0)
            let start=Vec2(0.5,0.5)-axis*0.5
            let projections=hits[slot].map { p -> Double in
                let q=Vec2((p.x-b.minX)/b.width,(p.y-b.minY)/b.height)
                return (q-start).dot(axis)
            }.sorted()
            // Visible-area quantiles, not a fixed cut through the bounding box.
            let percent=glint ? 86 : (hair ? 80 : 70)
            let edge=projections[projections.count*percent/100]
            let target=projections.count*(100-percent)/100
            let exposed=projections.filter { $0>=edge+0.008 }.count
            guard (0.05...0.95).contains(edge),exposed>=max(6,target/2),
                  exposed<=target+target/2,
                  projections.filter({ $0<=edge-0.008 }).count>=projections.count/2 else { continue }
            let other=DirectorCelPaint.colour(second)
            // On compact ornaments let the glint stop before the lit rim.
            // Keep a visible return to the original pigment on both sides.
            let lower=projections[projections.count*78/100]
            let upper=projections[projections.count*92/100]
            let inset=glint && min(b.width,b.height)>=max(b.width,b.height)*0.45 &&
                lower>=0.04 && upper<=0.97 && upper-lower>=0.055 && upper-lower<=0.25 &&
                projections.filter({ $0>lower+0.008 && $0<upper-0.008 }).count>=max(6,target/2) &&
                projections.filter({ $0>upper+0.008 }).count>=4
            if inset {
                art.shapes[slot].gradient=Gradient.ramp([(0,swatch),(lower-0.008,swatch),(lower+0.008,other),
                    (upper-0.008,other),(upper+0.008,swatch),(1,swatch)],from:start,to:start+axis)
            } else {
                art.shapes[slot].gradient=Gradient(stops:[
                    .init(offset:0,hex:swatch),.init(offset:edge-0.008,hex:swatch),
                    .init(offset:edge+0.008,hex:other),.init(offset:1,hex:other)
                ],start:start,end:start+axis)
            }
            if label=="披风" || label=="裙摆" {
                art.shapes[slot].motionShade=motionShade(.cloth,look)
            } else if label=="后发" {
                art.shapes[slot].motionShade=motionShade(.backHair,look)
            }
            result[i]=part.withArt(art)
            count += 1
        }
        return (result,count)
    }

    struct OriginalViewIdentity {
        let paintBands:Int
        let costumeDetails:Int
        let visibleEyes:Int
    }

    static let originalViewInstructions = """

    ORIGINAL ANGLE REGISTRATION. Use the accepted primary model sheet and actual visible material bands below. Draw a distinct native front or rear view of the SAME individual; not a mirror, crop, translation or flat recolour. Preserve the recurring upper hair/hat material and the upper and lower torso material families at approximately the same body heights. Match these actual broad visible bands, not colour chips hidden under later contours. Keep the normal neck and shoulder registration. Use the measured two-segment proportions for long bones and preserve the vertical ordering of clearly visible costume trim. Adapt the horizontal projection of joints for foreshortening. If front, carry forward the measured eye line and real editable eye paint below the brow. Match the supplied visible iris colours on the moving iris fills, retaining different colours for differently coloured eyes. Keep any glint separate. If rear, paint the back of the head and omit every eyeGroups/face marker; front facial skin, cheek plane and front-only adornments need not be visible. A rear plate still has to have its OWN readable connected hair/hat and body shadow planes. Keep only the same named costume and existing joint anatomy; do not introduce a replacement character, new garment, or background.
    """

    private struct ViewBand {
        var palette:[Pigment:Int] = [:]
        var y=0.0
        var count:Int { palette.values.reduce(0,+) }
        var certain:[Pigment] {
            let minimum=max(10,(count*12+99)/100)
            return palette.filter { $0.value>=minimum }.sorted { a,b in
                a.value==b.value ? a.key.hex<b.key.hex : a.value>b.value
            }.map(\.key)
        }

        var heights=[Pigment:Double]()
        func centre(_ colour:Pigment) -> Double {
            (heights[colour] ?? 0)/Double(max(1,palette[colour] ?? 0))
        }
        var orderedColours:[Pigment] {
            certain.sorted { a,b in
                let x=centre(a),y=centre(b)
                return x==y ? a.hex<b.hex : x<y
            }
        }

        // Two distinct and well separated visible trim colours must not
        // swap places. Ignore ambiguous pigment matches and small details.
        func keepsOrder(in next:Self) -> Bool {
            guard count>=64,next.count>=64 else { return true }
            let old=certain,new=next.certain
            func mate(_ c:Pigment) -> Pigment? {
                let candidates=new.filter { $0.distance(c)<=36 }
                guard candidates.count==1,let one=candidates.first,
                      old.filter({ $0.distance(one)<=36 }).count==1 else { return nil }
                return one
            }
            for (i,a) in old.enumerated() {
                guard let x=mate(a) else { continue }
                for b in old.prefix(i) {
                    guard let y=mate(b) else { continue }
                    let before=centre(a)-centre(b),after=next.centre(x)-next.centre(y)
                    if abs(before)>=0.24,abs(after)>=0.24,before*after<0 { return false }
                }
            }
            return true
        }

        func matches(_ proposal:Self,sourcePercent:Int = 45,viewPercent:Int = 55) -> Bool {
            let a=certain,b=proposal.certain
            guard !a.isEmpty,!b.isEmpty else { return false }
            func covered(_ colours:[Pigment:Int],by references:[Pigment]) -> Int {
                colours.reduce(0) { n,kv in n+(references.contains(where:{ $0.distance(kv.key)<=36 }) ? kv.value : 0) }
            }
            return covered(palette,by:b)*100 >= count*sourcePercent &&
                   covered(proposal.palette,by:a)*100 >= proposal.count*viewPercent
        }
    }

    private static func viewBand(_ part:DirectorPart,painter:[ArtProbe],rows:ClosedRange<Double>,
                                 columns:ClosedRange<Double>,owner:String? = nil) throws -> ViewBand {
        let b=part.art.bounds
        var samples=ViewBand()
        for y in 0..<12 {
            try Task.checkCancellation()
            for x in 0..<18 {
                let s=rows.lowerBound+(rows.upperBound-rows.lowerBound)*(Double(y)+0.5)/12
                let t=columns.lowerBound+(columns.upperBound-columns.lowerBound)*(Double(x)+0.5)/18
                let point=Vec2(b.minX+b.width*t,b.minY+b.height*s)
                guard let i=painter.lastIndex(where:{ $0.contains(point) }) else { continue }
                let front=painter[i]
                guard (owner.map { front.owner==$0 } ?? (front.layer==part.joint)),
                      let pigment=compositeInk(painter,through:i,point:point) else { continue }
                samples.palette[pigment,default:0] += 1
                samples.y += point.y
                samples.heights[pigment,default:0] += s
            }
        }
        return samples
    }

    private static func identityBands(head:DirectorPart,body:DirectorPart,
                                      painter:[ArtProbe]) throws -> [(String,ViewBand)] {
        let wide=0.12...0.88
        return [
            ("upper head",try viewBand(head,painter:painter,rows:(0.05...0.42),columns:wide,owner:head.joint)),
            ("upper torso",try viewBand(body,painter:painter,rows:(0.14...0.50),columns:wide,owner:body.joint)),
            ("lower torso",try viewBand(body,painter:painter,rows:(0.50...0.86),columns:wide,owner:body.joint))
        ]
    }

    /// Only neutral rigs with clearly extended long bones can serve as
    /// a reliable proportion reference. The artist sets the ratios.
    private struct BoneMeasure {
        let length:Double
        let split:Double
        let upright:Bool
        init?(_ part:DirectorPart,height:Double,minimumSpan:Double=40) {
            guard let limb=part.limb,height.isFinite,height>0 else { return nil }
            let a=limb.hinge-part.pivot,b=limb.tip-limb.hinge
            let span=a.length+b.length
            guard span.isFinite,span>=minimumSpan,a.length>=8,b.length>=8 else { return nil }
            split=a.length/span
            length=span/height
            upright=abs(a.y)>=0.70*a.length && abs(b.y)>=0.70*b.length && a.y*b.y>0
        }
    }

    private static let longLimbs=["近臂","远臂","近腿","远腿"]
    private static let costumeStrips=["衣领","腰封","近袖口","远袖口"]

    private static func checkBones(_ original:[DirectorPart],_ revised:[DirectorPart],sameView:Bool) throws {
        let left=VectorArt(shapes:original.flatMap { $0.art.shapes }).bounds.height
        let right=VectorArt(shapes:revised.flatMap { $0.art.shapes }).bounds.height
        for label in longLimbs {
            guard let old=original.first(where:{ $0.joint==label }),let new=revised.first(where:{ $0.joint==label }),
                  let a=BoneMeasure(old,height:left) else { continue }
            if sameView,let chain=old.limb {
                guard let next=new.limb,chain.end==nil || next.end != nil else {
                    throw DirectionFailure("原画精制 · 返修后\(label)丢失原有骨链或末端标记，请保留原有绑定。")
                }
            }
            // Allow a small retouch to move just below the reference cutoff.
            guard let b=BoneMeasure(new,height:right,minimumSpan:sameView ? 16 : 40) else {
                if sameView { throw DirectionFailure("原画精制 · 返修后\(label)的长骨过短，无法与主稿核对。") }
                continue
            }
            // Width can legitimately change in the front/back projection.
            guard sameView || (a.upright && b.upright) else { continue }
            let ratio=b.length/a.length
            guard abs(a.split-b.split)<=(sameView ? 0.10 : 0.16),
                  (sameView ? 0.78...1.28 : 0.68...1.47).contains(ratio) else {
                let joint=label.hasSuffix("臂") ? "肘" : "膝"
                throw DirectionFailure("原画精制 · \(label)的\(joint)关节分段或相对长度偏离主稿。请把\(joint)点放在两段骨长之和的约 \(Int((a.split*100).rounded()))% 处，保留原角色比例。")
            }
        }
    }

    /// Send verified material bands as existing model-sheet facts only.
    /// No original SVG, assets, production text or private device paths.
    static func originalViewModelSheet(_ original:[DirectorPart]) throws -> String {
        try DirectorPartLayout.check(original)
        guard let head=original.first(where:{ $0.joint=="头" }),let body=original.first(where:{ $0.joint=="躯干" }),
              original.reduce(0,{ $0+$1.art.shapes.count })<=Self.contourLimit(original) else {
            throw DirectionFailure("原画精制缺少已核对的主视图，不能生成相同角色的新视角。")
        }
        let painter=try artPainter(original,angle:nil)
        var lines=try identityBands(head:head,body:body,painter:painter).compactMap { label,band -> String? in
            guard band.count>=32,!band.certain.isEmpty else { return nil }
            return label+": "+band.certain.prefix(4).map(\.hex).joined(separator:", ")
        }
        let height=VectorArt(shapes:original.flatMap { $0.art.shapes }).bounds.height
        func level(_ y:Double) -> String { String(Int(y.rounded())) }
        lines.append("Register world y levels: crown \(level(head.art.bounds.minY)), neck \(level(head.pivot.y)), torso \(level(body.art.bounds.minY)) to \(level(body.art.bounds.maxY)), soles 0. Reproject x for this camera.")
        for label in longLimbs {
            guard let part=original.first(where:{ $0.joint==label }),let bone=BoneMeasure(part,height:height),
                  bone.length.isFinite,bone.length<10 else { continue }
            let span=Int((bone.length*100).rounded()),split=Int((bone.split*100).rounded())
            lines.append("\(label) two long bones: \(span)% of full height, hinge at \(split)% along chain, excluding palm/toe")
        }
        for label in costumeStrips {
            guard let item=original.first(where:{ $0.joint==label }) else { continue }
            let band=try viewBand(item,painter:painter,rows:0...1,columns:0...1)
            guard band.count>=24,!band.certain.isEmpty else { continue }
            lines.append("\(label) visible trim, top to bottom: "+band.orderedColours.prefix(3).map(\.hex).joined(separator:", "))
        }
        let centres=eyeCentres(head,painter)
        if !centres.isEmpty,centres.allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y) }) {
            let points=centres.map { "\(Int(($0.x*100).rounded()))%,\(Int(($0.y*100).rounded()))%" }
            lines.append("Visible eye centres x,y from head top left: "+points.joined(separator:" / ")+". Adapt x for a new angle.")
        }
        let irises=visibleIrisSwatches(head,painter:painter)
        if !irises.isEmpty { lines.append("visible iris fills: "+irises.map(\.hex).joined(separator:", ")) }
        return lines.isEmpty ? "" : "\nMeasured visible materials in the approved primary drawing: "+lines.joined(separator:" / ")
    }

    /// Use the marked area itself, including very small pupils. Compare a
    /// moving group to the socket beneath the entire group, not to a glint
    /// sitting on another moving shape.
    private static func visibleEyePaint(_ contour:Range<Int>,in box:Rect,painter:[ArtProbe],
                                        matching pigment:Pigment? = nil) -> Int {
        eyeSamples(contour,in:box,painter:painter,matching:pigment).count
    }

    // Measure the composite with and without this group. A glaze on
    // top of the lid may leave its contrast intact. A completely opaque
    // cover must never count, even when it belongs to the same head.
    private struct EyeRead {
        var seen=[(point:Vec2,paint:Pigment)]()
        var covered=[String:Int]()
        var faint=0
        var unsupported=0
        var through=0
        var hit=0
        var note:String {
            let layers=covered.keys.sorted { a,b in
                let x=covered[a] ?? 0,y=covered[b] ?? 0
                return x==y ? a<b : x>y
            }.prefix(5)
            let report=layers.map { $0+" "+String(covered[$0] ?? 0)+" 格" }.joined(separator:"、")
            return "原始命中 \(hit) 格，差值小于 14 有 \(faint) 格，缺少同层承托 \(unsupported) 格。" +
                (report.isEmpty ? "" : "上方覆盖层及从零开始的笔号 "+report+"。请检查其遮挡范围。")
        }
    }

    private static func readEye(_ contour:Range<Int>,in box:Rect,painter:[ArtProbe],
                                matching pigment:Pigment?=nil,composite:Bool,resolution:Int=6) -> EyeRead {
        var report=EyeRead()
        guard !box.isEmpty else { return report }
        let n=Double(resolution)
        for y in 0..<resolution {
            for x in 0..<resolution {
                let p=Vec2(box.minX+box.width*(Double(x)+0.5)/n,box.minY+box.height*(Double(y)+0.5)/n)
                guard let top=painter.lastIndex(where:{ $0.contains(p,includeEdge:false) }) else { continue }
                let face=painter[top],onTop=face.layer=="头" && contour.contains(face.slot)
                if !onTop {
                    guard composite,painter[..<top].contains(where:{
                        $0.layer=="头" && contour.contains($0.slot) && $0.contains(p,includeEdge:false)
                    }) else { continue }
                }
                report.hit+=1
                func blocked() {
                    if !onTop { report.covered[face.layer+"#"+String(face.slot),default:0]+=1 }
                    else { report.unsupported+=1 }
                }
                guard face.owner=="头",
                      let active=compositeInk(painter,through:top,point:p,includeEdge:false),
                      let below=painter[...top].lastIndex(where:{
                          ($0.layer != "头" || !contour.contains($0.slot)) && $0.contains(p,includeEdge:false)
                      }),painter[below].owner=="头",
                      let substrate=compositeInk(painter,through:below,point:p,excludingHead:contour,includeEdge:false) else {
                    blocked()
                    continue
                }
                guard active.distance(substrate)>=14 else {
                    if onTop { report.faint+=1 } else { blocked() }
                    continue
                }
                if let pigment,active != pigment { continue }
                if !onTop { report.through+=1 }
                report.seen.append((p,active))
            }
        }
        return report
    }

    private static func eyeSamples(_ contour:Range<Int>,in box:Rect,painter:[ArtProbe],
                                   matching pigment:Pigment? = nil) -> [(point:Vec2,paint:Pigment)] {
        readEye(contour,in:box,painter:painter,matching:pigment,composite:false).seen
    }

    /// The first moving fill is the iris. No inference from skin, brow,
    /// stationary marks or a tiny reflection on a hidden pupil.
    private static func visibleIrisSwatches(_ head:DirectorPart,painter:[ArtProbe]) -> [Pigment] {
        guard let groups=head.eyeGroups ?? head.profileEye.map({ [$0] }),
              head.withEyes(groups).eyeGroups==groups else { return [] }
        return groups.sorted { ($0.boxes(in:head.art)?.eye.center.x ?? 0) <
                               ($1.boxes(in:head.art)?.eye.center.x ?? 0) }.compactMap { group -> Pigment? in
            guard group.pupil>0,group.range(in:head.art) != nil else { return nil }
            let i=group.first+group.eye-group.pupil
            guard let iris=painter.first(where:{ $0.layer==head.joint && $0.slot==i }) else { return nil }
            if iris.authored != nil {
                // Compare visible colours, never an unexposed stop.
                let colors=eyeSamples(i..<(i+1),in:iris.bounds,painter:painter).map(\.paint)
                guard colors.count>=8 else { return nil }
                return colors.min { lhs,rhs in
                    colors.reduce(0){ $0+lhs.distance($1) } < colors.reduce(0){ $0+rhs.distance($1) }
                }
            }
            switch iris.field {
            case .solid(let pigment)?,.glint(let pigment,_,_,_)?:
                guard visibleEyePaint(i..<(i+1),in:iris.bounds,painter:painter,matching:pigment)>=8 else { return nil }
                return pigment
            default: return nil
            }
        }
    }

    private static func matchesIrises(_ a:[Pigment],_ b:[Pigment]) -> Bool {
        // A profile may reveal only one of two distinct iris colours.
        guard !a.isEmpty,!b.isEmpty else { return true }
        if a.count==2,b.count==2 {
            return (a[0].distance(b[0])<=36 && a[1].distance(b[1])<=36) ||
                   (a[0].distance(b[1])<=36 && a[1].distance(b[0])<=36)
        }
        return a.contains { source in b.contains { source.distance($0)<=36 } }
    }

    /// Read actual ink through vertical slices. Even a subpixel curved
    /// stroke can cross the cheek silhouette without its box leaving the
    /// head. Sample each occupied span on the painted planes below it.
    // The original long-shot drawing must stand on its own. The
    // optional close-up need not be accepted or even commissioned.
    struct FaceMap:Codable,Equatable,Sendable {
        let faceSurface,lips:[Int]

        func inserting(_ count:Int,at first:Int) -> Self {
            func shifted(_ i:Int)->Int { i>=first ? i+count : i }
            return .init(faceSurface:faceSurface.map(shifted),lips:lips.map(shifted))
        }
    }

    struct LipSeat {
        private let layers:[ArtProbe]
        let planes:Set<Int>
        let fit:DirectorInk.Registration

        init(_ head:VectorArt,planes:[Int],excluding:Set<Int>,fit:DirectorInk.Registration) {
            self.planes=Set(planes)
            self.fit=fit
            layers=head.shapes.indices.reversed().compactMap { index in
                guard !excluding.contains(index) else { return nil }
                let ring=LiveCloth.polygon(head.shapes[index])
                return ArtProbe(slot:index,layer:"头",owner:"头",ring:ring,bounds:Rect.bounding(points:ring),field:nil)
            }
        }

        /// Horizontal strips of the actual supporting paint in the
        /// same space as the lip handles. A row can have disjoint
        /// intervals or no exposed surface. No target is selected.
        func visibleStrips() -> [[Int]] {
            guard fit.scale>0 else { return [] }
            var result=[[Int]]()
            for y in stride(from:-750,through:750,by:125) {
                var runs=[y],left:Int?
                let v=(Double(y)-fit.dy)/fit.scale
                for x in stride(from:-1100,through:1120,by:20) {
                    let p=Vec2((Double(x)-fit.dx)/fit.scale,v)
                    let shown=x<=1100 && planes.contains(layers.first { $0.contains(p) }?.slot ?? -1)
                    if shown,left==nil { left=x }
                    if !shown,let a=left {
                        runs.append(a)
                        runs.append(x-20)
                        left=nil
                    }
                }
                result.append(runs)
            }
            return result
        }

        // A mouth may sit to either side and at any height. Report
        // intervals of visible paint, never a suggested mouth position.
        func survey(_ lines:[VectorShape],label:String,trace:Bool=true,eye:Int?=nil,blocked:([Int])->Void={ _ in }) -> String? {
            var missed=0,other=[Int:Int]()
            var misses=[Vec2](),points=0
            for shape in lines {
                let ring=LiveCloth.polygon(shape)
                let bounds=Rect.bounding(points:ring)
                guard !bounds.isEmpty,let last=ring.last else { continue }
                for c in 0..<24 {
                    let x=bounds.minX+bounds.width*(Double(c)+0.5)/24
                    var prior=last,ys=[Double]()
                    for next in ring {
                        if (prior.x<=x) != (next.x<=x) {
                            let ratio=(x-prior.x)/(next.x-prior.x)
                            ys.append(prior.y+(next.y-prior.y)*ratio)
                        }
                        prior=next
                    }
                    ys.sort()
                    for t in stride(from:1,to:ys.count,by:2) where ys[t]>ys[t-1] {
                        for weight in [0.15,0.5,0.85] {
                            let p=Vec2(x,ys[t-1]+(ys[t]-ys[t-1])*weight)
                            points+=1
                            if let top=layers.first(where:{ $0.contains(p) }) {
                                if planes.contains(top.slot) { continue }
                                other[top.slot,default:0]+=1
                            }
                            if misses.count<3 { misses.append(p) }
                            missed+=1
                        }
                    }
                }
            }
            #if ANIMUSE_FILM_HOST
            if trace,GLM54LiveTest.enabled {
                let subject=eye==nil ? "lip" : "base eye"
                print("Online \(subject) support · \(label) · \(points-missed)/\(points) · local width \(DirectorInk.meanWidth(lines)*fit.scale)")
            }
            #endif
            if points>=12,(eye==nil ? missed*5<=points : missed*20<=points*9) { return nil }
            func x(_ v:Double)->Int { Int((v*fit.scale+fit.dx).rounded()) }
            func y(_ v:Double)->Int { Int((v*fit.scale+fit.dy).rounded()) }
            let box=DirectorInk.paintBox(lines)
            let outside=misses.map { "[\(x($0.x)),\(y($0.y))]" }.joined(separator:",")
            let name=eye.map { "eyeGroups[\($0)] 的眼白" } ?? "口线"
            var report="\(name) \(missed)/\(points) 个着色点未落在露出的 faceSurface 上，问题靠近 \(outside)。"
            if !other.isEmpty {
                let byArea=other.keys.sorted {
                    let a=other[$0] ?? 0,b=other[$1] ?? 0
                    return a==b ? $0>$1 : a>b
                }
                blocked(byArea)
                let ids=byArea.prefix(5)
                report+="被这些笔画承托或遮住（编号/点数）"+ids.map { "\($0)/\(other[$0] ?? 0)" }.joined(separator:"、")+"。"
            }
            let span=Rect.bounding(points:layers.filter { planes.contains($0.slot) }.flatMap(\.ring))
            guard !box.isEmpty,!span.isEmpty else { return report }
            var heights=[box.minY,box.center.y,box.maxY]
            let dy=max(box.height,span.height/14)
            for scale in [-2.0,-1,1,2] { heights.append(box.center.y+scale*dy) }
            var seen=Set<Int>()
            for sy in heights.sorted() where seen.insert(y(sy)).inserted {
                var start:Int?,runs=[String]()
                for j in 0...112 {
                    let px=span.minX+span.width*Double(j)/112
                    let on=j<112 && planes.contains(layers.first(where:{ $0.contains(Vec2(px,sy)) })?.slot ?? -1)
                    if on,start==nil { start=x(px) }
                    if !on,let left=start {
                        if x(px)>left { runs.append("\(left)…\(x(px))") }
                        start=nil
                    }
                }
                report+=" y=\(y(sy)) 处脸面 x "+(runs.isEmpty ? "空" : runs.prefix(5).joined(separator:"、"))+"。"
            }
            return report
        }
    }

    /// Identify the actual lower contours exposed under a misplaced
    /// opening. These are the only additional contours the artist may
    /// address while correcting the eye group. Keep moving locks, speech
    /// and all eye groups independent, even when they happen to overlap.
    static func eyeUnderlay(_ head:Piece) -> [Int] {
        guard head.part=="头",head.directPaths,head.inkFailure==nil,
              let map=head.faceMap,!map.faceSurface.isEmpty,
              let rows=head.eyeGroups,(1...2).contains(rows.count) else { return [] }
        let art=DirectorPart("",0,0,head.paths.joined(separator:"\n")).art
        guard art.shapes.count==head.paths.count,
              (map.faceSurface+map.lips).allSatisfy(art.shapes.indices.contains) else { return [] }
        var groups=[DirectorPart.EyeGroup](),excluded=Set(map.lips)
        for row in rows {
            guard row.count==4 else { return [] }
            let group=DirectorPart.EyeGroup(first:row[0],eye:row[1],brow:row[2],pupil:row[3])
            guard let range=group.range(in:art) else { return [] }
            groups.append(group)
            excluded.formUnion(range)
        }
        var allowed=Set<Int>()
        for (i,group) in groups.enumerated() where group.pupil>0 {
            let opening=group.first+group.eye-group.pupil-1
            let skip=excluded.union(group.first..<art.shapes.count)
            let seat=LipSeat(art,planes:map.faceSurface,excluding:skip,fit:.init(scale:1,dx:0,dy:0))
            let missed=seat.survey([art.shapes[opening]],label:"",trace:false,eye:i) { allowed.formUnion($0) }
            if missed != nil { allowed.formUnion(map.faceSurface.filter { $0<group.first }) }
        }
        for lock in head.hair ?? [] {
            guard lock.count>=2,head.paths.indices.contains(lock[0]),lock[1]>0,lock[1]<=head.paths.count-lock[0] else { return [] }
            excluded.formUnion(lock[0]..<(lock[0]+lock[1]))
        }
        return allowed.subtracting(excluded).sorted()
    }

    static func checkBaseFace(_ parts:[Piece],bank:[[String]]?) throws {
        guard let head=parts.first(where:{ $0.part=="头" }),head.directPaths,head.inkFailure==nil else { return }
        let failure=DirectionFailure("请核对头层 faceSurface 和 lips，分别列出实际脸面和静态嘴部的从零起笔号，不含眼组、活动发束。四组独立口型或嘴部完全遮挡时 lips 用空数组。",redraw:.faceMap)
        guard let map=head.faceMap,Set(map.faceSurface).count==map.faceSurface.count,
              Set(map.lips).count==map.lips.count,map.lips.count<=6,
              (map.faceSurface+map.lips).allSatisfy(head.paths.indices.contains),
              Set(map.faceSurface).isDisjoint(with:map.lips),bank==nil || map.lips.isEmpty else { throw failure }
        let eyes=head.eyeGroups ?? []
        let moving=eyes.contains { $0.count==4 && $0[3]>0 }
        if map.lips.isEmpty,bank==nil,!moving { return }
        guard !map.faceSurface.isEmpty else { throw failure }
        let ids=Set(map.faceSurface+map.lips)
        for row in (head.eyeGroups ?? [])+(head.hair ?? []) where row.count>=2 {
            let first=row[0],count=row[1]
            guard head.paths.indices.contains(first),count>0,count<=head.paths.count-first else { continue }
            if !ids.isDisjoint(with:first..<(first+count)) { throw failure }
        }
        let art=DirectorPart("",0,0,head.paths.joined(separator:"\n")).art
        guard art.shapes.count==head.paths.count else { throw DirectorInk.required }
        // Eye visibility only proves that ink was not covered. A visible
        // iris can float on top of the hair. Test the actual opening on
        // paint below the group, ignoring later intentional occlusion.
        if moving {
            var excluded=Set(map.lips)
            var sockets=[(Int,DirectorPart.EyeGroup)]()
            for (i,row) in eyes.enumerated() where row.count==4 {
                let group=DirectorPart.EyeGroup(first:row[0],eye:row[1],brow:row[2],pupil:row[3])
                guard let range=group.range(in:art) else { continue }
                guard ids.isDisjoint(with:range) else { throw failure }
                excluded.formUnion(range)
                if group.pupil>0 { sockets.append((i,group)) }
            }
            for (i,group) in sockets {
                let last=group.first+group.eye-group.pupil-1
                let blocked=excluded.union(group.first..<art.shapes.count)
                let support=LipSeat(art,planes:map.faceSurface,excluding:blocked,fit:.init(scale:1,dx:0,dy:0))
                if let report=support.survey([art.shapes[last]],label:"opening \(last)",eye:i) {
                    throw DirectionFailure(report+"请核实眼组编号。用 retouch 保持透视及神情，把同组眼白、虹膜和眉线作为整体修到露出的脸面。眼白至少 55% 落在脸面，保留有意从上方覆盖眼睛的发束。",redraw:.eyeBinding(eyes.count))
                }
            }
        }
        let seat=LipSeat(art,planes:map.faceSurface,excluding:Set(map.lips),fit:.init(scale:1,dx:0,dy:0))
        if let bank {
            for (i,paths) in bank.enumerated() {
                let marks=DirectorPart("",0,0,paths.joined(separator:"\n")).art.shapes
                var blockers=[Int]()
                if let report=seat.survey(marks,label:"base switch \(i)",blocked:{ blockers=$0 }) {
                    var issue=DirectionFailure("第 \(i+1) 组"+report+"请在实际可见脸面内重画口型。",redraw:.mouths)
                    issue.lipCoverage=(blockers,paths)
                    throw issue
                }
            }
        } else {
            let marks=map.lips.map { art.shapes[$0] }
            var blockers=[Int]()
            if let report=seat.survey(marks,label:"base rest",blocked:{ blockers=$0 }) {
                var issue=DirectionFailure(report+"请核实脸面编号，按脸部透视重画原嘴部，保留原表情。",redraw:.faceMap)
                issue.lipCoverage=(blockers,map.lips.map { head.paths[$0] })
                throw issue
            }
        }
    }

    static func checkLipSurface(_ head:VectorArt,strokes:[[String]],issue:DirectorDetail,
                                fit:DirectorInk.Registration,silent:Bool) throws {
        guard !strokes.isEmpty,let ids=issue.faceSurface else { return }
        let seat=LipSeat(head,planes:ids,excluding:[],fit:fit)
        let correction:DirectorDetail.Section=silent ? .restMouth : .mouths
        for (i,cel) in strokes.enumerated() {
            try Task.checkCancellation()
            let lines=DirectorPart("",0,0,cel.joined(separator:"\n")).art.shapes
            guard lines.count==cel.count,!lines.isEmpty else { throw DirectorInk.required }
            var blockers=[Int]()
            if let report=seat.survey(lines,label:(silent ? "rest " : "switch ")+String(i),blocked:{ blockers=$0 }) {
                var fault=DirectionFailure("第 \(i+1) 组"+report+"请把嘴角和整个口形留在可见脸面。",close:correction)
                fault.portraitCoverage=(blockers,"第 \(i+1) 组口型。"+report)
                throw fault
            }
            let width=DirectorInk.meanWidth(lines)*fit.scale
            if silent && width<1.4 {
                let actual=String(format:"%.2f",width)
                throw DirectionFailure("闭口在局部画板上的有效线宽仅 \(actual)。请按实际面积加厚到平均至少 1.4 个局部单位，保留嘴角和表情。",close:correction)
            }
        }
    }

    /// Work on the submitted head before it is split into animated layers.
    /// Measure the filled opening, not the much larger Bezier control hull.
    /// A fringe painted over the skin is not exposed support for an eye.
    static func checkFaceSurface(_ art:VectorArt,issue:DirectorDetail,fit:DirectorInk.Registration) throws {
        let stop=issue.paths.count
        let bad=DirectionFailure("请在 faceSurface 里列出 paths 中承托眼睛的脸部底色、明暗切面索引，从 0 起，排除头发、轮廓和配饰。",close:.surface)
        guard let surface=issue.faceSurface,!surface.isEmpty,surface.count<=stop,
              Set(surface).count==surface.count,surface.allSatisfy(issue.paths.indices.contains),
              stop<art.shapes.count else { throw bad }
        let ids=Set(surface)
        for lock in issue.hair ?? [] where lock.count==7 {
            if lock[0]>=0,lock[0]<stop,lock[1]>=1,lock[1]<=stop-lock[0],
               !ids.isDisjoint(with:lock[0]..<(lock[0]+lock[1])) { throw bad }
        }
        func probe(_ i:Int) -> ArtProbe {
            let points=LiveCloth.polygon(art.shapes[i])
            return .init(slot:i,layer:"头",owner:"头",ring:points,bounds:Rect.bounding(points:points),field:nil)
        }
        let stack=(0..<stop).map(probe).reversed()
        func read(_ p:Vec2) -> Int? { stack.first(where:{ $0.contains(p) })?.slot }
        func x(_ v:Double) -> Int { Int((v*fit.scale+fit.dx).rounded()) }
        func y(_ v:Double) -> Int { Int((v*fit.scale+fit.dy).rounded()) }
        let span=DirectorInk.paintBox(Array(art.shapes.prefix(stop)))
        guard !span.isEmpty else { throw bad }
        var next=stop
        for (i,group) in issue.eyes.enumerated() {
            try Task.checkCancellation()
            let last=next+group.fixed.count-1
            guard last>=next,art.shapes.indices.contains(last) else {
                throw DirectionFailure("缺少可承托虹膜的眼白。",close:.eye(i))
            }
            next=last+1+group.iris.count+group.brow.count
            let opening=probe(last),b=opening.bounds
            var count=0,covered=0,hidden=[Int:Int]()
            for r in 0..<12 {
                for c in 0..<20 {
                    let p=Vec2(b.minX+b.width*(Double(c)+0.5)/20,b.minY+b.height*(Double(r)+0.5)/12)
                    guard opening.contains(p,includeEdge:false) else { continue }
                    count+=1
                    if let under=read(p) {
                        if ids.contains(under) { covered+=1 }
                        else { hidden[under,default:0]+=1 }
                    }
                }
            }
            let coverage=100*covered/max(1,count)
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled {
                print("Online face support · eye \(i) · \(covered)/\(count) aperture samples · \(surface.count) face planes")
            }
            #endif
            if count>=8,coverage>=78 { continue }
            // Send the model the observed support intervals on its own
            // canvas. Only the model chooses new contours, depth and scale.
            var rows=[String]()
            for sy in [b.minY,b.center.y,b.maxY] {
                var start:Int?,runs=[String]()
                for j in 0...96 {
                    let px=span.minX+span.width*Double(j)/96
                    let on=j<96 && ids.contains(read(Vec2(px,sy)) ?? -1)
                    if on,start==nil { start=x(px) }
                    if !on,let left=start {
                        runs.append("\(left)…\(x(px))")
                        start=nil
                    }
                }
                rows.append("y=\(y(sy)) 的可见脸面 x \(runs.isEmpty ? "空" : runs.joined(separator:"、"))")
            }
            let other=hidden.keys.sorted()
            let message="eyes[\(i)] 眼白在局部画板 x \(x(b.minX))…\(x(b.maxX))，只有 \(coverage)% 落在可见脸面上，需至少 78%。下方还出现 paths \(other)。"
            var failure=DirectionFailure(message+rows.joined(separator:"。")+"。请按面部透视重画这一只眼睛及眉毛。",close:.eye(i))
            let range="眼组 \(i) 的眼白 [\(x(b.minX)),\(y(b.minY)),\(x(b.maxX)),\(y(b.maxY))] 下方只有 \(coverage)% 可见脸面，需要 78%。"
            failure.portraitCoverage=(other,range)
            throw failure
        }
    }

    private struct EyeExposure {
        let eye:Int
        let iris:Int?
        var visible:Bool { eye>=3 && (iris.map { $0>=2 } ?? true) }
        var cause=""
    }

    private static func eyeExposure(_ head:DirectorPart,painter:[ArtProbe]) -> [EyeExposure] {
        let groups=head.eyeGroups ?? head.profileEye.map { [$0] } ?? []
        return groups.map { group in
            guard let eye=group.boxes(in:head.art)?.eye,group.range(in:head.art) != nil else {
                return EyeExposure(eye:0,iris:nil)
            }
            let end=group.first+group.eye
            let direct=head.inkIndex != nil
            let socket=readEye(group.first..<end,in:eye,painter:painter,composite:direct)
            let seen=socket.seen.count
            var irisSeen:Int?,cause=seen<3 ? socket.note : "",through=socket.through
            if group.pupil>0 {
                let moving=(end-group.pupil)..<end
                // The editor bounds include handles and a one-unit
                // picking margin on each side. Neither is iris paint.
                // Measure against the entire authored iris, *not* just
                // the portion exposed by the animated aperture. Keep
                // the 2/36 visibility threshold with 9x finer coverage.
                let shapes=Array(head.art.shapes[moving])
                let iris=direct ? DirectorInk.paintBox(shapes) : VectorArt(shapes:shapes).bounds
                let grid=direct ? 18 : 6,unit=grid*grid/36
                let result=readEye(moving,in:iris,painter:painter,composite:direct,resolution:grid)
                irisSeen=result.seen.count/unit
                if direct {
                    let contours=shapes.compactMap { shape -> ArtProbe? in
                        let ring=LiveCloth.polygon(shape)
                        guard ring.count>=3 else { return nil }
                        return ArtProbe(slot:0,layer:"头",owner:"头",ring:ring,bounds:Rect.bounding(points:ring),field:nil)
                    }
                    var raw=0
                    for y in 0..<grid {
                        for x in 0..<grid {
                            let p=Vec2(iris.minX+iris.width*(Double(x)+0.5)/Double(grid),
                                       iris.minY+iris.height*(Double(y)+0.5)/Double(grid))
                            if contours.contains(where:{ $0.contains(p,includeEdge:false) }) { raw+=1 }
                        }
                    }
                    if result.seen.count<2*unit,seen>=3 {
                        cause="虹膜笔 \(moving.lowerBound)…\(moving.upperBound-1)，共 \(grid*grid) 格，原笔命中 \(raw)，眼白裁切后 \(result.hit)，叠色可辨 \(result.seen.count)，至少 \(2*unit)。"+result.note
                    }
                    #if ANIMUSE_GLM_LIVE
                    let wide=VectorArt(shapes:shapes).bounds
                    let old=readEye(moving,in:wide,painter:painter,composite:true)
                    print("Online aperture · \(moving.lowerBound) · \(raw) raw · \(result.hit) clipped · \(result.seen.count)/324 distinct · padded \(old.seen.count)/36")
                    #endif
                } else if result.seen.count<2,seen>=3 { cause=result.note }
                through+=result.through
            }
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled,head.inkIndex != nil {
                let washes=painter.filter {
                    $0.layer==head.joint && (group.first..<end).contains($0.slot) && $0.authored != nil
                }.count
                print("Online eye exposure · \(group.first) · \(seen)/36 eye · \(irisSeen ?? -1)/36 iris · \(washes) washes")
            }
            #endif
            #if ANIMUSE_GLM_LIVE
            if direct,through>0 || !cause.isEmpty {
                print("Online eye composite · \(through) samples through glaze · "+cause)
            }
            #endif
            return EyeExposure(eye:seen,iris:irisSeen,cause:cause)
        }
    }

    private static func visibleEyeCount(_ head:DirectorPart,painter:[ArtProbe]) -> Int {
        eyeExposure(head,painter:painter).filter(\.visible).count
    }

    // Centroids are measured on the visible, contrasting paint of each
    // registered eye. A large hidden contour cannot artificially widen
    // the face. Keep a common head-relative scale across sizes.
    private static func eyeCentres(_ head:DirectorPart,_ painter:[ArtProbe]) -> [Vec2] {
        let box=head.art.bounds
        guard !box.isEmpty,let groups=head.eyeGroups ?? head.profileEye.map({ [$0] }),
              head.withEyes(groups).eyeGroups==groups else { return [] }
        return groups.compactMap { group -> Vec2? in
            guard let eye=group.boxes(in:head.art)?.eye else { return nil }
            let points=eyeSamples(group.first..<(group.first+group.eye),in:eye,painter:painter).map(\.point)
            guard points.count>=3 else { return nil }
            let c=points.reduce(Vec2.zero,+)/Double(points.count)
            return Vec2((c.x-box.minX)/box.width,(c.y-box.minY)/box.height)
        }.sorted { $0.x<$1.x }
    }

    private static func checkEyes(_ old:DirectorPart,_ new:DirectorPart,model:[ArtProbe],current:[ArtProbe],
                                  sameView:Bool,addingSpeech:Bool=false) throws {
        let a=eyeCentres(old,model),b=eyeCentres(new,current)
        guard !a.isEmpty else { return }
        let bad=DirectionFailure("原画精制 · 眼睛位置或眼距偏离主稿。请按原角色可见眼睛的中心位置重绘，保持双眼间距和眼线高度。")
        guard !b.isEmpty else { throw bad }
        if sameView && !addingSpeech {
            guard a.count==b.count,zip(a,b).allSatisfy({ abs($0.x-$1.x)<=0.12 && abs($0.y-$1.y)<=0.085 }) else { throw bad }
        }
        let yA=a.reduce(0.0) { $0+$1.y }/Double(a.count)
        let yB=b.reduce(0.0) { $0+$1.y }/Double(b.count)
        guard abs(yA-yB)<=0.11 else { throw bad }
        if a.count==2,b.count==2 {
            let gap=a[1].x-a[0].x,next=b[1].x-b[0].x
            guard abs(gap-next)<=(sameView ? 0.075 : 0.14) else { throw bad }
        }
        guard sameView else { return }
        let iris=visibleIrisSwatches(old,painter:model),repaired=visibleIrisSwatches(new,painter:current)
        guard !iris.isEmpty else { return }
        // On the SAME plate a mirrored pair changes a heterochromatic
        // character. A conversion to a speaking profile may show one eye.
        let matches=addingSpeech && iris.count != repaired.count ?
            !repaired.isEmpty && matchesIrises(iris,repaired) :
            iris.count==repaired.count && zip(iris,repaired).allSatisfy({ $0.distance($1)<=36 })
        guard matches else {
            throw DirectionFailure("原画精制 · 返修后可见虹膜的底色或左右顺序改变。请保留原有可动虹膜、左右瞳色和高光分层。")
        }
    }

    private static func checkCostume(_ a:[String:DirectorPart],_ b:[String:DirectorPart],
                                     model:[ArtProbe],current:[ArtProbe],key:String) throws -> Int {
        var details=0
        // A rear view may legitimately hide its front collar or buckle.
        // When a separately authored strip really shows in both views,
        // compare the pigments and height of the visible strip (not hidden art).
        for label in costumeStrips {
            guard let first=a[label],let second=b[label],let owner=DirectorPartLayout.owners[label],
                  let pa=a[owner],let pb=b[owner],pa.art.bounds.height>0,pb.art.bounds.height>0 else { continue }
            let band=try viewBand(first,painter:model,rows:0...1,columns:0...1)
            let rest=try viewBand(second,painter:current,rows:0...1,columns:0...1)
            guard band.count>=24,rest.count>=24 else { continue }
            let heightA=(band.y/Double(band.count)-pa.pivot.y)/pa.art.bounds.height
            let heightB=(rest.y/Double(rest.count)-pb.pivot.y)/pb.art.bounds.height
            guard abs(heightA-heightB)<=0.20,band.matches(rest,sourcePercent:40,viewPercent:45),
                  band.keepsOrder(in:rest) else {
                throw DirectionFailure("原画精制 · \(key)可见的\(label)饰边色或佩戴高度偏离主稿。")
            }
            details += 1
        }
        return details
    }

    /// A primary retake may have no front/rear plate to compare against.
    /// Register the replacement directly to the previously accepted cutout.
    static func requireOriginalRetake(_ revised:[DirectorPart],against original:[DirectorPart],
                                       addingSpeech:Bool=false) throws {
        try DirectorPartLayout.check(original)
        try DirectorPartLayout.check(revised)
        let a=Dictionary(uniqueKeysWithValues:original.map { ($0.joint,$0) })
        let b=Dictionary(uniqueKeysWithValues:revised.map { ($0.joint,$0) })
        guard let old=a["头"],let new=b["头"],Set(a.keys)==Set(b.keys) else {
            throw DirectionFailure("原画精制 · 返修必须保留定稿部件。")
        }
        try checkBones(original,revised,sameView:true)
        let model=try artPainter(original,angle:nil),current=try artPainter(revised,angle:nil)
        try checkEyes(old,new,model:model,current:current,sameView:true,addingSpeech:addingSpeech)
        _=try checkCostume(a,b,model:model,current:current,key:"返修")
    }

    /// An opt-in supplement to native distinct-portrait, exact rig/joint and
    /// locked costume checks. Verify visible pigments and registered landmarks
    /// on these two actual vector plates, not identity from a face classifier.
    @discardableResult
    static func requireOriginalViewIdentity(_ revised:[DirectorPart],against original:[DirectorPart],
                                            angle:DirectorBoard.ActorAngle,pairedTurn:Bool = false) throws -> OriginalViewIdentity {
        try DirectorPartLayout.check(original)
        try DirectorPartLayout.check(revised)
        let a=Dictionary(uniqueKeysWithValues:original.map { ($0.joint,$0) })
        let b=Dictionary(uniqueKeysWithValues:revised.map { ($0.joint,$0) })
        let key=angle.label
        guard Set(a.keys)==Set(b.keys),let sourceHead=a["头"],let sourceBody=a["躯干"],
              let head=b["头"],let torso=b["躯干"],
              original.reduce(0,{ $0+$1.art.shapes.count })<=Self.contourLimit(original),
              revised.reduce(0,{ $0+$1.art.shapes.count })<=Self.contourLimit(revised) else {
            throw DirectionFailure("原画精制 · \(key)必须保留同一演员的原画分层。")
        }
        let oldBox=VectorArt(shapes:original.flatMap { $0.art.shapes }).bounds
        let newBox=VectorArt(shapes:revised.flatMap { $0.art.shapes }).bounds
        guard oldBox.height>0,newBox.height>0,sourceHead.art.bounds.height>0,head.art.bounds.height>0 else {
            throw DirectionFailure("原画精制 · \(key)原画头部或全身比例不可读。")
        }
        func height(_ part:DirectorPart) -> Double {
            (part.pivot.y-part.art.bounds.minY)/part.art.bounds.height
        }
        let neckA=(sourceBody.pivot.y-sourceHead.pivot.y)/oldBox.height
        let neckB=(torso.pivot.y-head.pivot.y)/newBox.height
        guard abs(height(sourceHead)-height(head))<=0.18,abs(neckA-neckB)<=0.10 else {
            throw DirectionFailure("原画精制 · \(key)的颈轴或头身垂直关系偏离主稿。保留实际颈肩位置，横向可以透视缩短。")
        }
        for label in ["近臂","远臂","近腿","远腿"] {
            guard let old=a[label],let new=b[label] else { continue }
            func depth(_ mark:DirectorPart.Limb?) -> Int {
                guard let mark else { return 0 }
                return mark.end==nil ? 2 : 3
            }
            if pairedTurn,depth(old.limb) != depth(new.limb) {
                throw DirectionFailure("原画精制 · \(key)连续转身的\(label)须保留主稿同样的骨链级数和掌／趾标记，不能用静态轮廓代替。")
            }
            guard let u=old.limb,let v=new.limb else { continue }
            let left=[old.pivot,u.hinge,u.tip]+(u.end.map { [$0] } ?? [])
            let right=[new.pivot,v.hinge,v.tip]+(v.end.map { [$0] } ?? [])
            guard zip(left,right).allSatisfy({ x,y in
                abs((x.y-sourceHead.pivot.y)/oldBox.height-(y.y-head.pivot.y)/newBox.height)<=0.13
            }) else {
                throw DirectionFailure("原画精制 · \(key)的\(label)原画骨节高度偏离模特表。不用复制横向轮廓，请保留肩肘、髋膝等原注册比例。")
            }
        }

        try checkBones(original,revised,sameView:false)
        if angle == .back,head.eyeGroups != nil || head.profileEye != nil || head.frontMouths != nil {
            throw DirectionFailure("原画精制 · 背面不能申报正面眼眉原画或口型用眼部标记。")
        }
        let model=try artPainter(original,angle:nil),current=try artPainter(revised,angle:angle)
        let from=try identityBands(head:sourceHead,body:sourceBody,painter:model)
        let to=try identityBands(head:head,body:torso,painter:current)
        for (i,pair) in zip(from,to).enumerated() {
            let label=["头部上方发型或帽饰","上躯干","下躯干"][i]
            guard pair.0.1.count>=32,pair.1.1.count>=32,pair.0.1.matches(pair.1.1) else {
                throw DirectionFailure("原画精制 · \(key)的\(label)可见大色面与主稿不一致。请保留相同材质的主色和阴影，不能用隐藏色块或微小点缀充数。")
            }
        }
        _ = try verifyOriginalArtQuality(revised,head:head,body:torso,painter:current)

        let details=try checkCostume(a,b,model:model,current:current,key:key)
        var eyes=0
        if angle == .front {
            eyes=visibleEyeCount(head,painter:current)
            let sourceEyes=visibleEyeCount(sourceHead,painter:model)
            guard matchesIrises(visibleIrisSwatches(sourceHead,painter:model),
                                visibleIrisSwatches(head,painter:current)) else {
                throw DirectionFailure("原画精制 · 正面可见虹膜的颜色偏离主稿。请沿用角色设定中的虹膜色，保留独立的瞳孔和高光。")
            }
            try checkEyes(sourceHead,head,model:model,current:current,sameView:false)
            if let old=sourceHead.eyeLine,sourceEyes>0 {
                guard let new=head.eyeLine,eyes>=sourceEyes,abs(old.y-new.y)<=0.11,
                      (0.55...1.8).contains(new.height/old.height) else {
                    throw DirectionFailure("原画精制 · 正面没有保留主稿的可见眼线。请重画实际可见的原画眼眉并保留眼高，不要用被盖住的标注。")
                }
            }
            if let groups=head.eyeGroups,eyes != groups.count {
                throw DirectionFailure("原画精制 · 正面标记的眼眉须有实际可见的原画填色，不能盖在面层或发丝下面。")
            }
        }
        return .init(paintBands:to.count,costumeDetails:details,visibleEyes:eyes)
    }

    // "A readable silhouette" is a common design note for a fully drawn
    // character. Only an explicit silhouette treatment suppresses the pen.
    private static func silhouetteOnly(_ text:String) -> Bool {
        if ["silhouette","剪影"].contains(text.trimmingCharacters(in:.whitespacesAndNewlines)) { return true }
        return ["纯剪影","黑色剪影","黑剪影","剪影风","剪影画","剪影动画","剪影人物","只画剪影","仅有剪影",
                "silhouette only","silhouette-only","pure silhouette","black silhouette","silhouette style",
                "silhouette animation"].contains(where:text.contains)
    }

    static func omitsLinework(_ direction:String) -> Bool {
        let text=direction.lowercased()
        return silhouetteOnly(text) || ["无描边","无勾线","无线稿","无轮廓线","不描边","极简",
                                        "lineless","no outlines","no linework"].contains(where:text.contains)
    }

    /// Advisory on the final attempt. Do not force facial features onto a
    /// silhouette or interpret optional face anatomy from the palette.
    static func detailNotes(_ parts:[DirectorPart],style:String,closeUp:Bool = false) -> [String] {
        let text = style.lowercased()
        let simple = ["极简","无脸","无面","纯色","简笔","火柴人","minimal","faceless","stick figure"]
        guard !silhouetteOnly(text),!simple.contains(where:text.contains),let head = parts.first(where:{ $0.joint == "头" }),
              let body = parts.first(where:{ $0.joint == "躯干" }) else { return [] }
        func marks(_ part:DirectorPart) -> Int {
            let box = part.art.bounds
            let threshold = max(1,box.width*box.height*0.0005)
            let visible = part.art.shapes.filter { DirectorIdentityAnchor.area($0) >= threshold }
            return Set(visible.map(\.commands)).count
        }
        var notes = [String]()
        if marks(head) < 3 { notes.append("头部轮廓过少，请补齐发型或头部结构及面部特征") }
        if marks(body) < 2 { notes.append("躯干只有单层轮廓，请补充衣料、结构或配饰细节") }
        if closeUp,!omitsLinework(text),
           !["闭眼","遮眼","眼罩","面具","蒙面","masked","blindfold","eyes closed","closed eyes","hidden eyes"].contains(where:text.contains) {
            let eyes=head.eyeGroups ?? head.profileEye.map { [$0] } ?? []
            if eyes.isEmpty {
                notes.append("角色有近景。若眼睛可见，请把眼白、虹膜和眉毛分别画出，按当前格式标记 eyeGroups 或 faceInk，保留清楚的眉眼间距。若眼睛被遮挡，请保持原设定")
            } else if eyes.contains(where:{ eye in
                guard let boxes=eye.boxes(in:head.art) else { return false }
                return eye.clearance(in:head.art,eye:boxes.eye,brow:boxes.brow)<1.5
            }) {
                notes.append("眉眼过近，无法添加上眼睑线。请在同一横坐标处给眉毛与固定眼形留出笔线和动作所需的间距")
            } else if eyes.contains(where:{ eye in
                guard let slots=eye.range(in:head.art),eye.eye>=2 else { return true }
                return !head.art.shapes[slots.lowerBound].commands.contains { segment in
                    switch segment {
                    case .quad,.cubic: return true
                    default: return false
                    }
                }
            }) {
                notes.append("近景的眼睛过于简化。用 Q 或 C 曲线塑造上眼睑，把虹膜单独画在眼白内部，给视线留出移动空间")
            }
        }
        let a = head.art.bounds,b = body.art.bounds
        let gap = max(a.minX-b.maxX,b.minX-a.maxX,a.minY-b.maxY,b.minY-a.maxY)
        if gap > 12 && !["悬浮","分离","floating","detached"].contains(where:text.contains) {
            notes.append("头部与躯干之间有空隙，请核对颈部衔接")
        }
        return notes
    }

    /// A second pass for malformed drawing JSON only. Keep quoted text,
    /// escapes and numeric tokens intact. Never close a truncated drawing,
    /// splice separate answers, or invent missing coordinates.
    static func correctedJSON(_ document:Data) -> Data? {
        guard document.count <= 512*1024,let text=String(data:document,encoding:.utf8) else { return nil }
        var output=String.UnicodeScalarView()
        var stack=[Unicode.Scalar]()
        var previous:Unicode.Scalar?
        var quoted=false,escaped=false,changes=0
        var closedPiece=false
        for scalar in text.unicodeScalars {
            guard changes<=64 else { return nil }
            if quoted {
                if escaped { escaped=false }
                else if scalar=="\\" { escaped=true }
                else if scalar=="\"" { quoted=false; previous="\"" }
                else if scalar=="\r" || scalar=="\n" || scalar=="\t" {
                    output.append(" ")
                    changes+=1
                    continue
                }
                output.append(scalar)
                continue
            }
            if scalar==" " || scalar=="\r" || scalar=="\n" || scalar=="\t" {
                output.append(scalar)
                continue
            }
            var token=scalar
            if token=="，" { token=","; changes+=1 }
            if token=="：" { token=":"; changes+=1 }
            if stack.isEmpty && previous != nil { return nil }
            if let prior=previous {
                let joinedItems = stack.last=="[" &&
                    ((prior=="}" && token=="{") || (prior=="]" && token=="[") ||
                     (prior=="\"" && token=="\""))
                let joinedFields = stack.last=="{" && token=="\"" &&
                    (prior=="]" || prior=="}" || prior=="\"" || (48...57).contains(prior.value))
                if joinedItems || joinedFields { output.append(","); changes+=1 }
            }
            switch token {
            case "\"": quoted=true
            case "{","[":
                guard stack.count<32 else { return nil }
                stack.append(token)
            case "}": guard stack.popLast()=="{" else { return nil }
            case "]":
                // A complete portrait can end with ...figure}}]}.
                // The array end and outer object must both be present.
                // Never infer a missing value or close anything at EOF.
                if previous=="}",stack==["{","[","{"],!closedPiece {
                    stack.removeLast()
                    output.append("}")
                    changes+=1
                    closedPiece=true
                }
                guard stack.popLast()=="[" else { return nil }
            default: break
            }
            previous=token
            output.append(token)
        }
        guard !quoted,stack.isEmpty,(1...64).contains(changes) else { return nil }
        let data=Data(String(output).utf8)
        guard let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let pieces=root["pieces"] as? [[String:Any]] else { return nil }
        if closedPiece {
            guard changes==1,root.count==1,pieces.count==1,pieces[0]["part"] as? String=="头",
                  let portrait=pieces[0]["portrait"] as? [String:Any],portrait["figure"] is [String:Any],
                  let drawing=try? JSONDecoder().decode(DirectorDrawing.self,from:data),
                  let spec=drawing.pieces.first?.portrait,spec.figure != nil,
                  (try? spec.check()) != nil else { return nil }
        }
        return data
    }

    /// A nearby detached skirt can slide up to the waist as a single layer.
    /// Only fresh answers are eligible. Keep all paths, colours and indices.
    /// Far-away garments and gaps without a real painted seam still fail.
    static func alignSkirt(_ pieces:inout [Piece]) -> Int? {
        guard !pieces.contains(where:{ $0.directPaths }),DirectorPartLayout.accepts(pieces.map(\.part)),
              let index=pieces.firstIndex(where:{ $0.part=="裙摆" }),
              let body=pieces.first(where:{ $0.part=="躯干" }),
              pieces.reduce(0,{ $0+$1.paths.count })<=mostContours else { return nil }
        let skirt=pieces[index]
        guard skirt.underpaint == nil,(-999...999).contains(skirt.y) else { return nil }
        let dy=stageOffset(pieces.flatMap(\.paths).flatMap(contoursAsWritten))
        func ink(_ part:Piece) -> VectorArt? {
            let paths=part.paths.flatMap(contoursAsWritten).map { moved($0,by:dy) }
            guard !paths.isEmpty,paths.count<=mostContours,paths.allSatisfy(usableContour) else { return nil }
            return DirectorPart(part.part,0,0,paths.joined(separator:"\n")).art
        }
        guard let torso=ink(body),let cloth=ink(skirt) else { return nil }
        let a=torso.bounds,b=cloth.bounds
        let gap=b.minY-a.maxY
        let left=max(a.minX,b.minX),right=min(a.maxX,b.maxX)
        guard gap>=0,gap<=min(36,a.height*0.25),right-left>=12,
              left<a.center.x+0.2*a.width,right>a.center.x-0.2*a.width else { return nil }
        let onBody=Retouch.paintCoverage(torso,tolerance:0.1)
        let onCloth=Retouch.paintCoverage(cloth,tolerance:0.1)
        // Require a continuous run of samples on two different rows of
        // actual fill, not an intersection of padded render bounds.
        for extra in [12,16,20] {
            let lift=Int(ceil(gap))+extra
            guard lift<=48,b.minY-Double(lift)>=(-521) else { continue }
            var run=0
            for column in 1...15 {
                let x=left+(right-left)*Double(column)/16
                let lower=Vec2(x,a.maxY-4)
                let upper=Vec2(x,a.maxY-8)
                let offset=Vec2(0,Double(lift))
                guard onBody(upper),onBody(lower),onCloth(upper+offset),onCloth(lower+offset) else {
                    run=0
                    continue
                }
                run+=1
                if run<4 { continue }
                let paths=skirt.paths.map { moved($0,by:-lift) }
                guard paths.flatMap(contoursAsWritten).allSatisfy({ usableContour(moved($0,by:dy)) }) else { return nil }
                var aligned=pieces
                aligned[index]=Piece(part:skirt.part,x:skirt.x,y:skirt.y-lift,paths:paths,cel:skirt.cel)
                guard stageOffset(aligned.flatMap(\.paths).flatMap(contoursAsWritten))==dy else { return nil }
                pieces=aligned
                return lift
            }
        }
        return nil
    }

    /// Normalize only new cloud answers, before the normal geometry,
    /// original-art and performance checks. Never move the actual paths.
    /// Project a small placement error onto the artist's *existing* ink.
    /// Only the supplied joint coordinates can change. Never guess segments,
    /// reshape the painted limb, swing its direction or unplant a toe.
    private static func fitSuppliedChain(_ part:inout Piece,to art:VectorArt,offset:Int) -> Bool {
        guard let chain=part.limb,[4,6].contains(chain.count),
              chain.allSatisfy({ (-999...999).contains($0) }),
              (-999...999).contains(part.x),(-999...999).contains(part.y) else { return false }
        let original=[part.x,part.y]+chain
        var joints=[Vec2]()
        for i in stride(from:0,to:original.count,by:2) {
            joints.append(Vec2(Double(original[i]),Double(original[i+1]+offset)))
        }
        let rings=art.shapes.compactMap { shape -> (Rect,[Vec2])? in
            let points=LiveCloth.polygon(shape)
            return points.count>=3 ? (Rect.bounding(points:points),points) : nil
        }
        func covers(_ p:Vec2) -> Bool {
            for (box,path) in rings where box.contains(p) {
                var last=path[path.count-1],inside=false
                for q in path {
                    if (q.y>p.y) != (last.y>p.y) {
                        let x=q.x+(p.y-q.y)*(last.x-q.x)/(last.y-q.y)
                        if p.x<x { inside.toggle() }
                    }
                    last=q
                }
                if inside { return true }
            }
            return false
        }
        let leg=part.part=="近腿" || part.part=="远腿"
        let probes=[Vec2(2,0),Vec2(-2,0),Vec2(0,2),Vec2(0,-2)]
        func supported(_ point:Vec2,_ floor:Bool) -> Bool {
            let p=floor ? point-Vec2(0,1) : point
            guard covers(p) else { return false }
            return probes.filter { covers(p+$0) }.count>=2
        }
        // Optimize on the ink, including the span BETWEEN the supplied
        // joints. A point can be inside a cuff while the forearm cuts air.
        // Do not move a correctly supported chain to centre it cosmetically.
        let box=art.bounds
        func onFloor(_ i:Int) -> Bool { leg && i==3 && joints[i].y==0 }
        func available(_ list:[Vec2]) -> Bool {
            guard box.contains(list[0]) else { return false }
            for i in 1..<list.count {
                let a=joints[i]-joints[i-1],b=list[i]-list[i-1]
                guard a.length>=5,b.length>=8,b.length>=0.72*a.length,b.length<=1.28*a.length,
                      a.normalized.dot(b.normalized)>0.92 else { return false }
            }
            let limb=DirectorPart.Limb(hinge:list[1],tip:list[2],end:list.count==4 ? list[3] : nil)
            return limb.valid(from:list[0],in:box)
        }
        // Sampling at fixed fractions makes scores comparable for all
        // candidate lengths. Full vector validation is repeated afterwards.
        func cost(_ list:[Vec2]) -> Int {
            var missing=0
            for i in list.indices {
                if !supported(list[i],onFloor(i)) { missing+=24 }
                if i==0 { continue }
                for j in 1..<16 {
                    if !covers(list[i-1].lerp(list[i],Double(j)/16)) { missing+=1 }
                }
            }
            return missing
        }
        let originalCost=cost(joints)
        guard originalCost>0 else { return false }
        var fitted=joints
        for i in joints.indices {
            let foot=onFloor(i)
            guard !supported(joints[i],foot) else { continue }
            var best=12.001
            for dx in -12...12 {
                for dy in -12...12 where !foot || dy==0 {
                    let delta=Vec2(Double(dx),Double(dy))
                    guard delta.length<best else { continue }
                    let site=joints[i]+delta
                    guard supported(site,foot) else { continue }
                    fitted[i]=site
                    best=delta.length
                }
            }
        }
        var best=available(fitted) ? cost(fitted) : Int.max
        if best>=originalCost,available(joints) { fitted=joints;best=originalCost }
        // Search interior pivots only. Do not relocate a planted foot,
        // shoulder or hip to fix a bend. Tighten the lattice for the final
        // unit. Limit work even on a saturated, highly detailed drawing.
        if best>0,rings.count<=32,rings.reduce(0,{ $0+$1.1.count })<=1500 {
            for step in [4,1] {
                for i in 1..<(joints.count-1) where best>0 || fitted[i] != joints[i] {
                    if Task.isCancelled { return false }
                    let centre=step==4 ? joints[i] : fitted[i]
                    let radius=step==4 ? 12 : 3
                    var distance=fitted[i].distance(to:joints[i])
                    for dx in stride(from:-radius,through:radius,by:step) {
                        for dy in stride(from:-radius,through:radius,by:step) {
                            let site=centre+Vec2(Double(dx),Double(dy))
                            let d=site.distance(to:joints[i])
                            guard d<=12,site != fitted[i],supported(site,false) else { continue }
                            var trial=fitted
                            trial[i]=site
                            guard available(trial) else { continue }
                            let value=cost(trial)
                            if value<best || (value==best && d<distance) {
                                distance=d
                                fitted=trial
                                best=value
                            }
                        }
                    }
                }
            }
        }
        guard fitted != joints,best<originalCost,available(fitted) else { return false }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            let gap=zip(joints,fitted).map { $0.distance(to:$1) }.max() ?? 0
            print("Online constrained pivots · \(part.part) · \(originalCost) → \(best) coverage penalty · \(gap) maximum shift")
        }
        #endif
        part.x=Int(fitted[0].x)
        part.y=Int(fitted[0].y)-offset
        part.limb=fitted.dropFirst().flatMap { [Int($0.x),Int($0.y)-offset] }
        return true
    }

    static func repairBindingHints(_ pieces:inout [Piece],groundFeet:Bool) -> Int {
        guard DirectorPartLayout.accepts(pieces.map(\.part)),
              pieces.reduce(0,{ $0+$1.paths.count })<=mostContours else { return 0 }
        let dy=stageOffset(pieces.flatMap(\.paths).flatMap(contoursAsWritten))
        func paint(_ piece:Piece) -> VectorArt? {
            let paths=piece.paths.flatMap(contoursAsWritten).filter(spelled)
                .map { moved($0,by:dy) }.filter(usableContour)
            guard !paths.isEmpty else { return nil }
            let art=DirectorPart(piece.part,0,0,paths.joined(separator:"\n")).art
            return art.bounds.isEmpty ? nil : art
        }
        var changed=Set<Int>()
        // A sleeve or a fringe is driven by its owner. Discard stray
        // controls only, retaining all contours, cel and underpaint.
        for i in pieces.indices where DirectorPartLayout.owners[pieces[i].part] != nil {
            let piece=pieces[i]
            guard piece.limb != nil || piece.trail != nil || piece.embrace != nil ||
                  piece.hair != nil || piece.declaresEyeGroups || piece.eyeGroups != nil ||
                  piece.fingers != nil || piece.declaresFingers else { continue }
            pieces[i].removeIndependentSkeleton()
            changed.insert(i)
        }
        let torso=pieces.first(where:{ $0.part=="躯干" }).flatMap(paint)
        // Constrain the neck pivot only when it misses the shared paint.
        // The artist's original outline and relative position are immutable.
        if let torso,let i=pieces.firstIndex(where:{ $0.part=="头" && $0.portrait==nil }),
           let head=paint(pieces[i]) {
            let a=Retouch.paintCoverage(torso,tolerance:0.1)
            let b=Retouch.paintCoverage(head,tolerance:0.1)
            let pin=Vec2(Double(pieces[i].x),Double(pieces[i].y)+Double(dy))
            if !a(pin) || !b(pin) {
                var found:Vec2?,range=12.001
                for y in -12...12 {
                    for x in -12...12 {
                        let offset=Vec2(Double(x),Double(y))
                        guard offset.length<range else { continue }
                        let test=pin+offset
                        guard a(test),b(test) else { continue }
                        let pad=2.0
                        let core=[Vec2(pad,0),Vec2(-pad,0),Vec2(0,pad),Vec2(0,-pad)]
                        guard core.allSatisfy({ a(test+$0) && b(test+$0) }) else { continue }
                        found=test
                        range=offset.length
                    }
                }
                if let target=found {
                    pieces[i].x=Int(target.x)
                    pieces[i].y=Int(target.y)-dy
                    changed.insert(i)
                }
            }
        }
        for i in pieces.indices {
            let source=pieces[i]
            let arm=source.part=="近臂" || source.part=="远臂"
            let leg=source.part=="近腿" || source.part=="远腿"
            guard arm || leg,let art=paint(source) else { continue }
            if fitSuppliedChain(&pieces[i],to:art,offset:dy) { changed.insert(i) }
            guard arm || (leg && groundFeet) else { continue }
            let piece=pieces[i]
            let b=art.bounds
            let pivot=Vec2(Double(piece.x),Double(piece.y)+Double(dy))
            let inside=Retouch.paintCoverage(art,tolerance:0.1)
            if arm,attached(pivot,to:b,tolerance:jointTolerance)==nil,let torso {
                // Look for actual overlap in the upper arm and upper
                // trunk. A detached arm still requires a fresh drawing.
                let body=torso.bounds
                let torsoPaint=Retouch.paintCoverage(torso,tolerance:0.1)
                let bottom=min(b.minY+b.height*0.28,body.minY+body.height*0.45)
                let top=max(b.minY,body.minY)
                let left=max(b.minX,body.minX),right=min(b.maxX,body.maxX)
                guard right-left>=3,bottom-top>=3 else { continue }
                let target=Vec2((left+right)/2,(top+bottom)/2)
                var best:Vec2?
                for j in 1...7 {
                    for k in 1...7 {
                        let point=Vec2((left+(right-left)*Double(j)/8).rounded(),
                                       (top+(bottom-top)*Double(k)/8).rounded())
                        guard point.distance(to:pivot)<=12,inside(point),torsoPaint(point) else { continue }
                        if let marks=piece.limb {
                            guard marks.allSatisfy({ (-999...999).contains($0) }),
                                  let aligned=moved(marks,by:dy),
                                  let link=chain(aligned,from:point,in:b),link.hinge.y>point.y else { continue }
                        }
                        if let prior=best,prior.distance(to:target)<=point.distance(to:target) { continue }
                        best=point
                    }
                }
                if let best {
                    pieces[i].x=Int(best.x)
                    pieces[i].y=Int(best.y)-dy
                    changed.insert(i)
                }
            }
            // Seat a supplied toe on the ground only when the drawing
            // already has that joint, and the sole reaches the actual floor.
            // VectorArt.bounds includes a render margin. Verify ground
            // contact on the actual contour, not the padded rectangle.
            if leg,let marks=piece.limb,marks.count==6,
               marks.allSatisfy({ (-999...999).contains($0) }),
               let aligned=moved(marks,by:dy),let joint=attached(pivot,to:b,tolerance:jointTolerance),
               let pair=Self.chain(Array(aligned.prefix(4)),from:joint,in:b),
               pair.tip.y <= -8,pair.tip.y>joint.y,inside(pair.tip),inside(pair.hinge) {
                if aligned[5]==0 || abs(aligned[5])>12 { continue }
                let x=aligned[4]
                guard let supplied=source.limb,supplied.count==6,
                      supplied.allSatisfy({ (-999...999).contains($0) }),
                      hypot(Double(x-supplied[4]),Double(supplied[5]+dy))<=12 else { continue }
                let toe=Vec2(Double(x),0)
                guard inside(toe),inside(toe+Vec2(0,-0.75)),inside(toe+Vec2(0,-2)),
                      DirectorPart.Limb(hinge:pair.hinge,tip:pair.tip,end:toe).valid(from:joint,in:b) else { continue }
                pieces[i].limb=Array(marks.prefix(4))+[x,-dy]
                changed.insert(i)
            }
        }
        return changed.count
    }

    /// The actor as its usable pieces. What the model got wrong on a detail is
    /// dropped or eased here and the actor stands; only a drawing that lacks a
    /// head, a torso, its size or most of its contours is refused and redrawn.
    func parts(speaking:Bool=false) throws -> [DirectorPart] {
        if let head=pieces.first(where:{ $0.portrait?.figure != nil }),let spec=head.portrait,let figure=spec.figure {
            guard pieces.count==1,head.part=="头",head.paths.isEmpty else { throw DirectorFigure.invalid }
            return try figure.parts(spec,speaking:speaking)
        }
        let direct=pieces.contains(where:{ $0.directPaths })
        // An authored layer must survive unchanged. Archived projects
        // can still use the saved contour repair path below.
        if let issue=DirectorPartLayout.issue(pieces.map(\.part)) { throw DirectionFailure(issue) }
        let read = pieces.map { piece -> Piece in
            let paths = piece.paths.flatMap(contoursAsWritten)
            guard paths != piece.paths else { return piece }
            if piece.directPaths,paths.count==piece.paths.count {
                var prepared=piece
                prepared.paths=paths
                return prepared
            }
            // A packed path can change all subsequent path numbers.
            return Piece(part: piece.part, x: piece.x, y: piece.y, paths: paths, limb: piece.limb, embrace: piece.embrace,
                         trail:piece.trail,cel:paths.count == piece.paths.count ? piece.cel : nil,
                         hair:paths.count == piece.paths.count ? piece.hair : nil,
                         fingers:paths.count == piece.paths.count ? piece.fingers : nil,
                         eyeGroups:paths.count == piece.paths.count ? piece.eyeGroups : nil)
        }
        let offset = Self.stageOffset(read.flatMap(\.paths))
        let standing = Self.onStage(read, by:offset)
        if direct {
            for piece in standing {
                let faulty=piece.paths.indices.filter { !Self.usableContour(piece.paths[$0]) }
                guard piece.directPaths,!piece.paths.isEmpty,faulty.isEmpty else {
                    throw DirectionFailure("角色层 \(piece.part) 没有可用笔画或登记后有无效轮廓 \(faulty.prefix(12))。下标从零开始。请只修复这层，保留关节位置与表演。",
                                           redraw:.parts([piece.part]))
                }
            }
        }
        let offered = direct ? standing : standing.compactMap { piece -> Piece? in
            if piece.portrait != nil { return piece }
            let paths = piece.paths.filter(Self.usableContour)
            guard !paths.isEmpty else { return nil }
            return paths.count == piece.paths.count ? piece
                : Piece(part: piece.part, x: piece.x, y: piece.y, paths: paths, limb: piece.limb, embrace: piece.embrace, trail: piece.trail)
        }
        for piece in pieces where DirectorPartLayout.owners[piece.part] != nil {
            guard piece.limb == nil, piece.trail == nil, piece.embrace == nil, piece.eyeGroups == nil,
                  piece.hair == nil, piece.fingers == nil,offered.contains(where:{ $0.part == piece.part }) else {
                throw DirectionFailure("\(piece.part) 需要有效轮廓，不能另设骨链或面部标记。",
                                       redraw:direct ? .parts([piece.part]) : nil)
            }
        }
        var portraitHead:DirectorPart?
        if let piece=offered.first(where:{ $0.portrait != nil }),let portrait=piece.portrait {
            guard piece.part=="头",piece.paths.isEmpty else { throw DirectorPortrait.invalid }
            portraitHead=try portrait.head(at:Vec2(Double(piece.x),Double(piece.y)),speaking:speaking)
        }
        let n = offered.reduce(portraitHead?.art.shapes.count ?? 0) { $0 + $1.paths.count }
        let limit=direct ? Self.finishedInkLimit : Self.contourLimit(portraitHead.map { [$0] } ?? [])
        if let issue=DirectorPartLayout.issue(offered.map(\.part)) { throw DirectionFailure(issue) }
        guard (14...limit).contains(n) else {
            let rows=offered.map { $0.part+" "+String($0.paths.count) }.joined(separator:"、")
            throw DirectionFailure("原画共 \(n) 笔，允许 14…\(limit) 笔。分层数量为 \(rows)。请调整笔数并核对层内下标。")
        }
        var result: [DirectorPart] = []
        for p in offered {
            if p.portrait != nil,let portraitHead { result.append(portraitHead); continue }
            let paths = p.paths.joined(separator: "\n")
            let bounds = DirectorPart(p.part, 0, 0, paths).art.bounds
            guard !bounds.isEmpty else {
                throw DirectionFailure("角色层 \(p.part) 未成面，请用有效的闭合轮廓重画这层。",redraw:direct ? .parts([p.part]) : nil)
            }
            // The joint is checked against the model's own parsed artwork. A
            // joint a little outside its piece is the attachment the model
            // meant, two units under the chin or past the shoulder seam, and is
            // moved onto the edge of that piece. One far away would turn on a
            // spot that is not its joint: an ornament so drawn is left out, a
            // head, a torso or a limb is refused and redrawn.
            guard let joint = Self.attached(Vec2(Double(p.x), Double(p.y)), to: bounds, tolerance: Self.jointTolerance) else {
                if direct {
                    throw DirectionFailure("角色层 \(p.part) 轴心 [\(p.x),\(p.y)] 在本层画面外。请在真实接缝处重设轴心并重交这一层。",
                                           redraw:.parts([p.part]))
                }
                guard Self.optionalPieces.contains(p.part) else {
                    throw DirectionFailure("角色部件「\(p.part)」的旋转轴不在该部件原画范围内。请将轴点放在部件与相邻关节的连接位置后重绘。")
                }
                continue
            }
            var part = DirectorPart(p.part, joint.x, joint.y, paths)
            if part.art.shapes.count == p.paths.count {
                part = DirectorCelPaint.apply(p.cel,to:part).withHair(p.locks(offset:offset))
                if p.directPaths { part=part.withApertures(p.eyes()) }
                part=part.withEyes(p.eyes())
            }
            if let points = p.embrace {
                // An embrace-ready mark is optional; the torso stays without it.
                guard p.part == "躯干", p.limb == nil, p.trail == nil, points.count == 4 else { result.append(part); continue }
                let marks = [Vec2(Double(points[0]),Double(points[1])),Vec2(Double(points[2]),Double(points[3]))]
                guard points.enumerated().allSatisfy({ i,v in (i%2 == 0 ? -240...240 : -520...0).contains(v) }),
                      DirectorPart.validEmbrace(marks,in:bounds) else { result.append(part); continue }
                result.append(part.withEmbrace(marks))
                continue
            }
            if let coordinates = p.limb ?? p.trail?.points {
                let strip = p.trail != nil
                let allowed = strip
                    ? ["尾", "衣带"].contains(p.part) && (p.trail?.keys != nil || (1...100).contains(p.trail?.flex ?? 0))
                    : ["近臂", "远臂", "近腿", "远腿"].contains(p.part)
                if let chain = allowed ? Self.chain(coordinates, from: part.pivot, in: bounds) : nil {
                    if let trail=p.trail {
                        let binding=DirectorPart.Trail(chain:chain,flex:trail.flex,keys:trail.keys)
                        if trail.keys != nil {
                            let placed=[chain.hinge,chain.tip]+[chain.end].compactMap { $0 }
                            guard placed.count*2==coordinates.count,placed.enumerated().allSatisfy({ i,point in
                                point==Vec2(Double(coordinates[2*i]),Double(coordinates[2*i+1]))
                            }) else {
                                throw DirectionFailure("\(p.part) 的 points 有坐标超出轮廓范围，或末段折返。请把各点放在自身笔画内，保留全部段数。",redraw:.trailKeys([p.part],rebind:true))
                            }
                            do { try binding.inspect(from:part.pivot,shots:1440) }
                            catch let issue as DirectionFailure { throw DirectionFailure(issue.message,redraw:.trailKeys([p.part],rebind:false)) }
                        }
                        part=part.withTrail(binding)
                    }
                    else {
                        part = part.withLimb(chain)
                        if part.art.shapes.count == p.paths.count {
                            part = part.withFingers(p.digits(offset:offset))
                        }
                    }
                }
                if p.trail?.keys != nil,part.trail==nil {
                    throw DirectionFailure("\(p.part) 的 points 无法绑定。各段长度至少 8，两个相邻方向夹角不超过 90°，轴点和所有端点位于该层轮廓范围内。",redraw:.trailKeys([p.part],rebind:true))
                }
                // A legacy strip that cannot bend stays rigid. So does a limb the
                // model got wrong: on 2026-12-18 an actor was refused twice in
                // a row for a toe drawn ten units past the foot. The storyboard
                // is settled against the finished artwork afterwards, so a
                // performance that needs a joint this drawing lacks is left out
                // of its shot, not paid for with the whole film.
            }
            result.append(part)
        }
        if pieces.contains(where:{ $0.directPaths }) {
            guard pieces.allSatisfy({ $0.directPaths }),result.map(\.joint)==pieces.map(\.part) else {
                throw DirectionFailure("装配没有保留原画全部图层，请检查各层的路径和轴点。")
            }
            for i in result.indices {
                if let bands=pieces[i].washes {
                    var art=result[i].art
                    guard bands.count<=32,art.shapes.count==pieces[i].paths.count else {
                        throw DirectionFailure("角色色层与底稿的路径数不一致。")
                    }
                    var covered=Set<Int>()
                    for band in bands {
                        for j in try band.indices(art.shapes.count) {
                            guard covered.insert(j).inserted else { throw DirectionFailure("角色同一笔只能着色一次。") }
                            try band.wash.paint(&art.shapes[j])
                        }
                    }
                    result[i]=result[i].withArt(art)
                }
                result[i].inkIndex=i
                if pieces[i].part=="头" { result[i].inkFace=pieces[i].faceMap }
                if let track=pieces[i].inkMovement {
                    guard DirectorPartLayout.freeOwner(result[i].joint) != nil else { throw DirectorInk.required }
                    result[i].inkMovement=try track.onActor(result[i].art,dy:offset)
                }
                if let plate=pieces[i].ground {
                    guard result[i].joint=="躯干" else { throw DirectorInk.Ground.invalid }
                    result[i].floorInk=try plate.art()
                }
            }
        }
        for i in result.indices {
            if let hint = pieces.first(where:{ $0.part == result[i].joint })?.underpaint {
                result[i].hiddenInk = Self.hiddenArt(hint,offset:offset)
            }
        }
        // Pieces left out above may have thinned the actor below its own rule.
        try DirectorPartLayout.check(result)
        let b = VectorArt(shapes:result.flatMap { $0.art.shapes }).bounds
        guard DirectorInk.coversFigure(b) else {
            let metrics=[b.minX,b.minY,b.maxX,b.maxY,b.width,b.height].map { String(format:"%.2f",$0) }
            let core=result.filter { ["头","躯干","近臂","远臂","近腿","远腿"].contains($0.joint) }
            let spans=core.map { layer -> String in
                let box=layer.art.bounds
                return layer.joint+" ["+[box.minX,box.minY,box.maxX,box.maxY].map { String(format:"%.1f",$0) }.joined(separator:",")+"]"
            }
            let message="全身稿 [左,上,右,下,宽,高] 为 \(metrics)。高至少 250，当前高度下宽至少 \(DirectorInk.coordinate(DirectorInk.minimumSpan(height:b.height)))，脚底 y 要进入 -36…0。装配后各层边界 "+spans.joined(separator:"、")+"。"
            #if ANIMUSE_GLM_LIVE
            print("Online figure range · \(metrics) · \(spans)")
            #endif
            if direct,b.maxY < -36 {
                let legs=core.map(\.joint).filter { $0=="近腿" || $0=="远腿" }
                let why="请依据原髋部、躯干接缝和视角补全下肢及落地轮廓，保留脚的动作和已完成的上半身。"
                if legs.isEmpty {
                    throw DirectionFailure(message+why,redraw:.limbs(["远腿","近腿"]))
                }
                throw DirectionFailure(message+why,redraw:.parts(legs))
            }
            throw DirectionFailure(message+"请按全身统一比例调整构图与登记。")
        }
        return result
    }
}

/// A model-authored set rendered as ordinary editable native vector layers.
/// No lookup by stock theme name and no substitution on invalid output.
struct DirectorScenery: Codable, Sendable {
    struct Piece: Codable, Sendable {
        enum Depth: String, Codable, Hashable, Sendable { case far, mid, near }
        struct Light: Codable, Sendable, Equatable {
            var path: Int
            var to: String
            let angle: Int
            enum Field: String, Codable, Sendable {
                case glow, vertical, pool, glass, reflection, mountain, terrace, district
                case burnished, dial, skyMirror, lantern, beacon, towers, auditorium, pendant, sconces, inlay, stationBeam
            }
            var field: Field? = nil
            // Paint the base cel to its intended colours even when no
            // subsequent ink pass is commissioned. All stops and their
            // positions belong to the original drawing.
            var axis:[Int]? = nil
            var radial:[Int]? = nil
            var ramp:[DirectorFinish.Wash.ColourKey]? = nil
            var alpha:Int? = nil
            var end:Int? = nil

            func pigment() throws -> DirectorFinish.Wash? {
                guard axis != nil || radial != nil || ramp != nil || alpha != nil || end != nil else { return nil }
                guard field==nil,(axis==nil && radial==nil) || angle==0 else {
                    throw DirectionFailure("lights 用 axis 或 radial 时省略 angle 或写 0。不能使用内置 field。")
                }
                var shade=DirectorFinish.Wash()
                shade.angle=(axis==nil && radial==nil) ? angle : nil
                shade.axis=axis
                shade.radial=radial
                shade.ramp=ramp
                shade.alpha=alpha
                shade.end=end
                shade.to=to
                return shade
            }
        }
        let name: String
        var paths: [String]
        var foreground: Bool? = nil
        var lights: [Light]? = nil
        var cutouts: [String]? = nil
        var opacity: Int? = nil
        var depth:Depth? = nil
        // Only the leading brush contours participate. A director may add
        // stationary ornament and lights on the very same plane.
        enum Motion: String, Codable, Sendable {
            case rain, shimmer, cloudsLeft, cloudsRight, rainGlass, pineLeft, pineRight, cityWater
            var count:Int {
                switch self {
                case .rain: return 32
                case .shimmer: return 20
                case .rainGlass: return 13
                case .cityWater: return 35
                case .cloudsLeft,.cloudsRight: return 21
                case .pineLeft,.pineRight: return 33
                }
            }
        }
        var motion:Motion? = nil
        // Expand the vehicle once, then retain its registration and local
        // story beats with the plate across autosave and shot retiming.
        struct Transit:Codable,Sendable,Equatable {
            enum Kind:String,Codable,Sendable { case tracks,train,ferry }
            struct Travel:Codable,Sendable,Equatable {
                enum Action:String,Codable,Sendable { case arrive,depart,pass }
                enum Direction:String,Codable,Sendable { case left,right }
                let action:Action
                let direction:Direction
                let first:Int
                var last:Int?
            }
            let kind:Kind
            let contact:Int
            var travel:Travel?
        }
        var transit:Transit? = nil
        // Only perspective paving carries a ground response. Old, fully
        // expanded sets and arbitrary painted paths remain matte by default.
        var pavingWetness:Int? = nil
        // One-based shot within this location. The model supplies the
        // event, never a frame number on a particular export clock.
        var lampOn:Int? = nil
        // The pane indices point into this exact drawing. Keep the
        // event in local shot units so a recut can move it intact.
        struct Building:Codable,Sendable,Equatable {
            enum Kind:String,Codable,Sendable { case entrance,workshop }
            let kind:Kind
            let panes:[Int]
            let ignite:Int?
            let reverse:Bool
            // A waterfront is registered only from the paired native
            // brushes. An old set or a freehand building has no partner.
            struct Shore:Codable,Sendable,Equatable {
                let water:String
                let horizon,edge:Int
            }
            var shore:Shore? = nil
        }
        var building:Building? = nil
        // Local cuts where the solo actor actually watches this fixture.
        // Omitted on older drawings and when the landmark is only scenery.
        var watch:[Int]? = nil
        // Relative story events survive retiming and drawing checkpoints.
        // Each shot number belongs to this location, like lampOn and watch.
        struct Tick:Codable,Sendable,Equatable {
            let shot:Int
            let minutes:Int
            var peak:Int? = nil
        }
        var ticks:[Tick]? = nil
        // An insert can depict a detail on an existing surface. Its
        // contours are stored once in local drawing coordinates. Keep the
        // supporting contour and registration with the expanded artwork.
        struct Surface:Codable,Sendable,Equatable {
            enum Kind:String,Codable,Sendable { case weld,scratch,crack }
            let kind:Kind
            let source:String
            let support:Int
            let x,y:Int
            var origin:Vec2 { Vec2(Double(x),Double(y)) }
            static let units=16
            static let centre=Vec2(960,540)
            func place(_ local:VectorArt) -> VectorArt {
                let s=1.0/Double(Self.units)
                let map=AffineTransform.translation(origin) * AffineTransform.scale(s,s)
                    * AffineTransform.translation(Self.centre * -1)
                return local.transformed(by:map)
            }
        }
        var surface:Surface? = nil
        var inserts:[[Int]]? = nil
        var gaze:[[Int]]? = nil
        var movement:DirectorInk.Movement? = nil
        var washes:[DirectorFinish.Band]? = nil
        // Non-codable, request-local. An incomplete layer has NO paths.
        var held:DirectorInk.Held? = nil
        var attachment:DirectorInk.Attachment? = nil
        private enum CodingKeys: String, CodingKey { case name, paths, foreground, lights, cutouts, opacity, depth, motion, pavingWetness, lampOn, building, watch, ticks, surface, transit, movement, inserts, gaze, washes, attachment }
        /// A contour the model wrapped in an object is the same contour.
        private enum Contour: Decodable {
            case text(String), wrapped(String?)
            init(from decoder: Decoder) throws {
                let value = try decoder.singleValueContainer()
                if let text = try? value.decode(String.self) { self = .text(text); return }
                struct Wrapped: Decodable { let path: String? }
                self = .wrapped((try? value.decode(Wrapped.self))?.path)
            }
            var string: String? {
                switch self {
                case .text(let path): return path
                case .wrapped(let path): return path
                }
            }
        }
    }
    let background: String
    var pieces: [Piece]
    var landmark:String? = nil
    // Preserve the approved night air for the final style pass, even
    // when reopening a set without the temporary brush layout.
    var nightAir:String? = nil
    // The commissioning decoder supplies this marker. No visual inference
    // from silhouettes or paint order can opt an authored drawing into the
    // old set builders. Keep the marker on save, reopen and restaging.
    var issuedInk:Bool? = nil
    private enum CodingKeys: String, CodingKey { case background, pieces, landmark, nightAir, issuedInk }

    static let instructions = """
    Draw one ORIGINAL production background for the supplied story and location. Return strict JSON only.
    Return an object with background (six hex digits) and pieces (an ordered array of objects with name and paths). Paths is a nonempty list of coloured path strings.
    Use 3-12 named editable depth layers in painter order (far to near), up to 40 paths per layer, 12–160 total. A path can be a filled area or an open pressure stroke. Allocate space for the foreground and the subject where the linework will be most visible. Canvas 1920x1080, y down, support the supplied feet at their exact coordinates, otherwise use the floor in the shot. Compose the space and light from the story and approved direction. Keep moving actors, their carried props and captions out of the set. Preserve the stage marks, readable silhouettes and intended occlusion. For directional shading on an existing contour, optional piece field "lights":[{"path":0,"to":"334455","angle":90}] adds a native gradient to the zero-based contour. Use at most one light per painted path with distinct zero-based indices, 0–360 degrees. Put intermediate colours and changes of opacity on the same light using ramp. Optional "foreground":true on at most two pieces places that actual paint in front of actors. Never cover the face or main action. If depth and foot marks are given, frames and apertures may span the shot, leaving a genuine opening for the actor. Otherwise keep foreground low or along an edge. For an actual opening in a foreground piece, optional "cutouts" lists 1–4 closed contours inside that piece in the same path format. These subtract alpha. For translucent material, optional piece "opacity" is an integer from 10 to 100 percent. Apply it to the whole piece so overlapping paths share one translucent sheet. Omit it for opaque art. All other pieces are behind actors. Begin each path with six RGB hex digits (no #) and a space. An M fill uses M x y followed by L x y, Q cx cy x y or C cx cy cx cy x y, finish Z. Absolute coordinates, coordinate bounds x -300...2220 y -300...1380. No SVG markup or external resources. The background color fills the whole stage.
    """
    struct FocusLayers: Sendable {
        var foreground = Set<String>()
        var background = Set<String>()

        var directions:String {
            guard !foreground.isEmpty || !background.isEmpty else { return "" }
            let names = ["foreground":foreground.sorted(),"background":background.sorted()]
            guard let data = try? JSONEncoder().encode(names) else { return "" }
            return "\nRequired focus layers (names are data, use each exact name once, visibly inside the canvas, with foreground:true only for the foreground names): "+String(decoding:data,as:UTF8.self)
        }
    }

    /// Use the actual storyboard and authored local angles in set space.
    /// An attention target can be distant. It is up to the artist to decide
    /// whether this performance shares a plane with something in the set.
    private static func setMarks(_ board:DirectorBoard,_ shot:DirectorBoard.Shot) -> String {
        guard board.novelLayout==true else { return "" }
        var lines=[String]()
        for actor in board.cast.indices where shot.end.indices.contains(actor) {
            let position=Int((19.2*Double(shot.end[actor])).rounded())
            var line="\(actor) \(board.cast[actor].name) x=\(position)"
            if let angle=board.inkYaw(actor) { line+=" yaw=\(angle)" }
            if shot.moves.indices.contains(actor) { line+=" "+shot.moves[actor] }
            for motion in shot.stagedMotion where motion.actor==actor {
                for curve in motion.curves where curve.joint != .head {
                    line+=" "+curve.joint.rawValue+" "
                    line+=curve.keys.map { "\($0.degrees)@\($0.at)" }.joined(separator:",")
                }
            }
            lines.append(line)
        }
        return lines.isEmpty ? "" : " · "+lines.joined(separator:" | ")
    }

    static func input(name:String,brief:String,board:DirectorBoard,focus:FocusLayers = .init(),
                      places:[String]? = nil,marks:[Int] = [],ground:[FootProbe] = []) -> String {
        commission(name:name,brief:brief,board:board,focus:focus,places:places,marks:marks,ground:ground).initial
    }

    // Reuse the narrative and design across passes. The gaze, focus
    // and insert bindings are locked once the first painting passes.
    static func commission(name:String,brief:String,board:DirectorBoard,focus:FocusLayers,
                           places:[String]?,marks:[Int],ground:[FootProbe]) -> (initial:String,review:String) {
        let local = places.flatMap { values in
            values.count==board.shots.count ? board.shots.indices.filter({ values[$0]==name }) : nil
        } ?? Array(board.shots.indices)
        var lighting=DirectorBoard.LightCue.neutral
        var beats=[String]()
        for (i,shot) in board.shots.enumerated() {
            let previous=lighting
            lighting=shot.lightCue ?? previous
            if local.contains(i) {
                let light=previous == lighting ? lighting.rawValue : previous.rawValue+" → "+lighting.rawValue
                let framing=board.originalLook?.name == nil ? "" : " · \(shot.lens) · 本场第\(beats.count+1)镜"
                let release=shot.faceBeat?.lowersGaze==true ? " · 视线下移" : ""
                let staging=setMarks(board,shot)
                beats.append("镜 \(i+1): \(shot.beat)\(framing)\(release) · light \(light)\(staging)")
            }
        }
        let floor:String
        if !ground.isEmpty {
            floor="\nYour stage foot positions [x,y], both in pixels. Paint continuous visible support through these positions, including the actual travel midpoints. "+ground.map(\.label).joined(separator:" ")
        } else {
            floor=marks.isEmpty ? "" : "\nActor foot marks on this set (% stage width, x multiplied by 19.2, floor y≈880) "+marks.map { String($0) }.joined(separator:", ")
        }
        let original=FilmAgentStory.storyBody(FilmAgentStory.routingBrief(brief)).map { FilmAgentStory.shotBeatAlignment(FilmAgentStory.storyBeats($0)) } ?? []
        let aligned=original.count==board.shots.count ? local.compactMap { original[$0] } : []
        // Associate each source line with its actual local exposure.
        // A cut to an eye may still belong to the previous fixation.
        // Do not compress away an unassigned establishing or exit shot.
        let context:String
        if board.originalLook?.name != nil,!aligned.isEmpty {
            context=local.enumerated().compactMap { n,i in
                original[i].map { "本场第\(n+1)镜原文「\($0)」" }
            }.joined(separator:" / ")
        } else { context=board.originalLook != nil && !aligned.isEmpty ? aligned.joined(separator:" / ") : brief }
        let layout=board.originalLook?.settingDirection.map {
            "\n"+$0+" Decide what lies at each depth from the shot and action. A looked-at subject can be distant. If the story requires touching the set, align the relevant surface with the actor's reach at the intended moment. Keep the key silhouette and its action readable."
        } ?? ""
        let separate=Set(local.compactMap { board.shots[$0].prop }).sorted()
        let separateKey=board.novelLayout==true && !separate.isEmpty ?
            "\nSeparately drawn moving objects in this location, identified by the director. Omit these from every fixed layer, including any resting copy. Draw their supporting surfaces and visible surroundings only. Object IDs (data): "+separate.joined(separator:", ") : ""
        let actorKey = board.novelLayout==true ? """

        Actor data in each shot gives index, name, final stage x in pixels, optional facing yaw (0 front, negative left, positive right), move and any authored local arm rotations as signed degrees@shotPercent. For an unmirrored downward bind, positive shoulder angles turn the arm to screen left and negative to screen right. Each child rotation adds to its parent. The angles describe the planned performance. Use them to compose this location. Do not paint the actors into the set.
        """ : ""
        let story="Location: \(name)\nShared art direction: \(board.sharedAssetDirection)\(layout)\(actorKey)\(separateKey)\nStory data: \(context)\nShots staging here: " +
            beats.joined(separator:" / ")+floor
        let bindings=focus.directions+insertDirections(local.map { board.shots[$0] })+gazeBrief(board)
        return (story+bindings,story)
    }

    static func insertDirections(_ shots:[DirectorBoard.Shot]) -> String {
        let numbers=shots.indices.filter { shots[$0].lens==DirectorBoard.DetailLens.fixture.rawValue }.map { $0+1 }
        guard !numbers.isEmpty else { return "" }
        return """

        For each 主景特写 (local shot numbers \(numbers)), mark exactly what should fill the frame. Add "inserts":[[localShot,firstPathIndex,count]] to the piece containing the actual drawing. A row names one or more consecutive paths in this piece, starting at zero-based firstPathIndex. Mark just the subject, not the surrounding surface. Later pieces cover earlier paint. Make sure the marked paths remain visible after ALL layers are stacked. The lens exposes the set without performers. Leave room for framing on all four sides even during movement. Width 610 or less, height 318 or less, long side at least 18. Paint enough detail to hold up in close-up. Use a new row for each insert, even for a repeated subject. Do not duplicate the object.
        """
    }

    static let focusInstructions = "\nThis location is used for rack focus. Include at least one separate foreground:true layer visibly inside the canvas, with a clear view of the actors through actual negative space."

    static func visibleForeground(_ layer: Layer) -> Bool {
        let bounds = layer.bounds
        return layer.tags.contains("film-original-foreground") && bounds.maxX > 0 &&
            bounds.minX < 1920 && bounds.maxY > 0 && bounds.minY < 1080
    }

    private static func validContour(_ value:String) -> Bool {
        DirectorInk.scenery.coordinates(value) != nil
    }

    /// A contour that is within the grammar, parses to one shape and covers area.
    static func usableContour(_ value: String) -> Bool {
        guard validContour(value) else { return false }
        let art = DirectorPart("", 0, 0, value).art
        return art.shapes.count == 1 && !art.bounds.isEmpty
    }

    /// What a scene can lose without losing the scene. Every rule the model
    /// breaks on a detail is repaired here instead of refusing the drawing.
    /// On 2026-12-18, with the same model, four scenes in a row were refused,
    /// each for one detail: a foreground band that began two units above the
    /// line, a layer drawn as a single contour, a contour that did not start
    /// with M. `foreground` places a layer in front of the actors and is allowed
    /// for at most two pieces that keep to one side or sit low along the bottom.
    /// Returns the scene and what was changed, for the diagnostic log.
    func settled() -> (scene: DirectorScenery, report: String) {
        var contours = 0, lights = 0, layers = 0, named = 0, placed = 0, tinted = false
        var cutoutsDropped = 0, opacityDropped = 0
        var foreground: [Int] = []
        var kept: [Piece] = []
        var names: Set<String> = []
        // The instruction says six digits and no #; a model that writes the
        // usual #RRGGBB has still named one colour.
        var ink = background.trimmingCharacters(in: .whitespacesAndNewlines)
        if ink.count == 7, ink.first == "#" { ink = String(ink.dropFirst()); tinted = true }
        for (index, piece) in pieces.enumerated() {
            var paths: [String] = []
            var retainedIndices: [Int:Int] = [:]
            var dropped = 0
            for (oldIndex, rawPath) in piece.paths.enumerated() {
                let opened = contoursAsWritten(rawPath).filter(Self.usableContour)
                guard !opened.isEmpty else { dropped += 1; continue }
                retainedIndices[oldIndex] = paths.count
                paths += opened
            }
            contours += dropped
            guard !paths.isEmpty else { layers += 1; continue }
            let originalLights = piece.lights ?? []
            var seen = Set<Int>()
            let validLights = originalLights.compactMap { light -> Piece.Light? in
                guard let path = retainedIndices[light.path], (0...360).contains(light.angle),
                      light.to.range(of: #"^[A-Fa-f0-9]{6}$"#, options: .regularExpression) != nil,
                      seen.insert(path).inserted else { return nil }
                var remapped=light
                remapped.path=path
                return remapped
            }
            let lightsKept = issuedInk==true ? validLights : Array(validLights.prefix(8))
            lights += originalLights.count - lightsKept.count
            // The name is what the editor lists the layer by. One that is
            // missing, too long, invisible or already taken gives way to the
            // layer's own number.
            var name = piece.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty || name.count > 48 || name.rangeOfCharacter(from: .controlCharacters) != nil || names.contains(name) {
                named += 1
                name = "第 \(index + 1) 层"
                var n = 2
                while names.contains(name) { name = "第 \(index + 1) 层 #\(n)"; n += 1 }
            }
            names.insert(name)
            var settled = Piece(name: name, paths: paths, foreground: piece.foreground, lights: lightsKept.isEmpty ? nil : lightsKept)
            settled.depth = piece.depth
            settled.surface = piece.surface
            if paths==piece.paths {
                settled.inserts=piece.inserts
                settled.gaze=piece.gaze
                settled.movement=piece.movement
                settled.attachment=piece.attachment
                settled.washes=piece.washes
                settled.transit=piece.transit
                settled.lampOn=piece.lampOn
                settled.building=piece.building
                settled.watch=piece.watch
                settled.ticks=piece.ticks
            }
            if let wet=piece.pavingWetness,(0...100).contains(wet),piece.paths.count>=37,
               paths.prefix(37).elementsEqual(piece.paths.prefix(37)) {
                settled.pavingWetness=wet
            }
            if let motion=piece.motion, piece.paths.count>=motion.count,
               paths.prefix(motion.count).elementsEqual(piece.paths.prefix(motion.count)) {
                settled.motion=motion
            }
            if settled.foreground == true {
                let bounds = DirectorPart(name, 0, 0, paths.joined(separator: "\n")).art.bounds
                let allowed = placed < 2 && (bounds.maxX <= 400 || bounds.minX >= 1520 || bounds.minY >= 900)
                if allowed { placed += 1 } else { settled.foreground = nil; foreground.append(index + 1) }
            }
            let openings = piece.cutouts ?? []
            if !openings.isEmpty {
                let art = DirectorPart(name,0,0,paths.joined(separator:"\n")).art
                let verified = settled.foreground == true ? Array(openings.flatMap(contoursAsWritten).filter {
                    Self.usableContour($0) && Self.insideOpening($0,in:art.bounds)
                }.prefix(4)) : []
                cutoutsDropped += openings.count-verified.count
                settled.cutouts = verified.isEmpty ? nil : verified
            }
            if let opacity = piece.opacity {
                if (10...100).contains(opacity) { settled.opacity = opacity }
                else { opacityDropped += 1 }
            }
            kept.append(settled)
        }
        var report: [String] = []
        if tinted { report.append("底色") }
        if contours > 0 { report.append("轮廓 \(contours) 条") }
        if lights > 0 { report.append("灯光 \(lights) 条") }
        if layers > 0 { report.append("整层 \(layers) 个") }
        if named > 0 { report.append("层名 \(named) 个") }
        if cutoutsDropped > 0 { report.append("开孔 \(cutoutsDropped) 条") }
        if opacityDropped > 0 { report.append("不透明度 \(opacityDropped) 层") }
        if !foreground.isEmpty { report.append("前景 \(foreground.map { "第 \($0) 层" }.joined(separator: "、"))") }
        return (DirectorScenery(background: ink, pieces: kept,landmark:landmark,nightAir:nightAir,issuedInk:issuedInk), report.joined(separator: "、"))
    }

    private static func insideOpening(_ path:String,in bounds:Rect) -> Bool {
        let cut = DirectorPart("开孔",0,0,path).art.bounds
        return !cut.isEmpty && cut.minX > bounds.minX && cut.maxX < bounds.maxX &&
            cut.minY > bounds.minY && cut.maxY < bounds.maxY
    }

    // Each path already has one editable gradient slot. A cap on the
    // number of paths bounds both memory and shader work. Independent
    // surfaces need not compete for an arbitrary first eight places.
    // A path can carry only one editable gradient. Let the artist select
    // the record to keep in a duplicate group. The engine never chooses
    // one by position or by colour, even when the records look identical.
    func lightChoices(_ requested:[String]) -> [[String]] {
        let keys=Set(requested)
        var result=[[String]]()
        for (i,piece) in pieces.enumerated() {
            guard let lights=piece.lights else { continue }
            let offsets=Dictionary(grouping:lights.indices,by:{ lights[$0].path })
            for path in offsets.keys.sorted() {
                guard let ids=offsets[path],ids.count>1,piece.paths.indices.contains(path) else { continue }
                let labels=ids.map { "\(i)#\($0)" }
                if Set(labels).isSubset(of:keys) { result.append(labels) }
            }
        }
        return result
    }

    private func checkLightRows() throws {
        var failed=[String](),reasons=[String]()
        for (layer,piece) in pieces.enumerated() {
            guard let lights=piece.lights,!lights.isEmpty else { continue }
            guard lights.count<=192 else { throw DirectionFailure("lights 数量过多，每个已画路径最多一次。") }
            let grouped=Dictionary(grouping:lights.indices,by:{ lights[$0].path })
            for (slot,light) in lights.enumerated() {
                let address="\(layer)#\(slot)"
                var why:String?
                if !piece.paths.indices.contains(light.path) {
                    why="path \(light.path) 不在本层 0…\(piece.paths.count-1)"
                } else if (grouped[light.path]?.count ?? 0)>1 {
                    why="第 \(light.path) 笔重复指定，请选择一条色阶并撤回其他冲突项"
                } else if light.field != nil || !(0...360).contains(light.angle) ||
                            light.to.range(of:#"^[A-Fa-f0-9]{6}$"#,options:.regularExpression)==nil {
                    why="核对 to、angle、path，省略 field"
                } else if light.axis != nil || light.radial != nil || light.ramp != nil ||
                            light.alpha != nil || light.end != nil {
                    do {
                        guard let pigment=try light.pigment() else { throw DirectorInk.required }
                        var probe=VectorShape(fillHex:"#000000",commands:[])
                        try pigment.paint(&probe,scene:true,probe:true)
                    } catch let issue as DirectionFailure {
                        var description=issue.message
                        if let steps=light.ramp {
                            description+=" 本条 ramp.at=\(steps.prefix(9).map(\.at))，0 和 100 已由路径颜色和 to 指定，中间只列 1…99。"
                        }
                        if let radial=light.radial { description+=" radial=\(Array(radial.prefix(5)))。" }
                        if let axis=light.axis { description+=" axis=\(Array(axis.prefix(6)))。" }
                        if let a=light.alpha { description+=" alpha=\(a)。" }
                        if let a=light.end { description+=" end=\(a)。" }
                        why=description
                    }
                }
                if let why {
                    #if ANIMUSE_GLM_LIVE
                    if failed.count<6 { print("Online light limits · \(address) · \(why.prefix(300))") }
                    #endif
                    failed.append(address)
                    if reasons.count<12 { reasons.append(address+" "+why) }
                }
            }
        }
        guard !failed.isEmpty else { return }
        #if ANIMUSE_GLM_LIVE
        print("Online light conflicts · \(failed.count) records · \(Array(failed.prefix(12)))")
        #endif
        throw DirectionFailure("场景 lights 仅修正下列层号#色阶序号，均从 0 起。"+reasons.joined(separator:"。"),
                               redraw:.lightRows(failed))
    }

    func layers(requiresFocusForeground: Bool = false,focus:FocusLayers = .init()) throws -> [Layer] {
        // The same text is the model's correction hint. It names the rule and
        // the layer by number, never the provider's own words.
        func invalid(_ reason: String,planes:Bool=false) -> DirectionFailure {
            DirectionFailure("AI 原创场景未通过图层、路径或画幅检查（\(reason)）；未使用内置场景替代。",redraw:planes && issuedInk==true ? .planes : nil)
        }
        guard background.range(of:#"^[A-Fa-f0-9]{6}$"#,options:.regularExpression) != nil else {
            throw invalid("background 须是 6 位十六进制颜色，不带 #")
        }
        // The instruction asks for 3-12 layers and 12-100 contours. A model
        // that draws a few more has drawn more, not a scene that cannot be used.
        guard pieces.allSatisfy({ $0.held==nil }) else { throw invalid("仍有未完成的错笔返修") }
        guard (3...16).contains(pieces.count) else { throw invalid("pieces 需要 3–16 层，当前 \(pieces.count) 层") }
        guard Set(pieces.map(\.name)).count == pieces.count else { throw invalid("各层的 name 不能重复") }
        guard pieces.filter({ $0.foreground == true }).count <= 2 else { throw invalid("标 foreground 的图层最多 2 层",planes:true) }
        let total = pieces.reduce(0) { $0+$1.paths.count }
        guard (12...320).contains(total) else { throw invalid("轮廓总数需为 12–320，当前 \(total)") }
        if issuedInk==true { try checkLightRows() }
        let sky = VectorShape(fillHex:"#"+background,commands:Shapes.rect(Rect(minX:-300,minY:-300,maxX:2220,maxY:1380)))
        var result = [DirectorStage.vector("原创底色",[sky],-900)]
        for (index,piece) in pieces.enumerated() {
            try Task.checkCancellation()
            // One-based: the model counts layers the way the JSON lists them.
            let which = "第 \(index + 1) 层"
            guard !piece.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, piece.name.count <= 48,
                  piece.name.rangeOfCharacter(from:.controlCharacters) == nil else {
                throw invalid("\(which)的 name 需为 1–48 个可见字符")
            }
            guard (1...112).contains(piece.paths.count) else {
                throw invalid("\(which)需要 1–112 条轮廓，当前 \(piece.paths.count) 条")
            }
            if let contour = piece.paths.firstIndex(where: { !Self.validContour($0) }) {
                throw invalid("\(which)第 \(contour + 1) 条轮廓不合规：6 位十六进制颜色、空格、M x y，接 L、Q 或 C 的绝对坐标，以 Z 结尾；x 在 -300…2220，y 在 -300…1380")
            }
            let art = DirectorPart(piece.name,0,0,piece.paths.joined(separator:"\n")).art
            guard art.shapes.count == piece.paths.count, !art.bounds.isEmpty else { throw invalid("\(which)的轮廓无法解析") }
            var shapes = art.shapes
            let lights = piece.lights ?? []
            guard (issuedInk==true || lights.count<=8),Set(lights.map(\.path)).count==lights.count else {
                throw invalid("\(which)的 lights 最多 8 条，path 不能重复")
            }
            for light in lights {
                guard shapes.indices.contains(light.path), (0...360).contains(light.angle),
                      light.to.range(of:#"^[A-Fa-f0-9]{6}$"#,options:.regularExpression) != nil else {
                    throw invalid("\(which)的 lights 需要 0 起算的有效 path、0–360 的 angle 和 6 位十六进制颜色的 to")
                }
                let source=shapes[light.path].fillHex
                if issuedInk==true,light.field != nil {
                    throw invalid("\(which)请在实际笔画上指定色阶。")
                }
                if let pigment=try light.pigment() {
                    do { try pigment.paint(&shapes[light.path],scene:true) }
                    catch let error as DirectionFailure {
                        throw invalid("\(which) lights 的 path \(light.path) · "+error.message)
                    }
                } else if light.field == .burnished {
                    // Alternate a broad reflected environment and a narrow
                    // hot edge across a turned metal surface. The key can
                    // change sides without mirroring the clock hands.
                    let shade="#"+light.to
                    let gold=HexColor.mix(source,shade,0.32)
                    let high=HexColor.mix(source,"#FFF8E5",0.61)
                    let right=light.angle<90
                    let start=Vec2(right ? 0 : 1,0),end=Vec2(right ? 1 : 0,1)
                    shapes[light.path].gradient = .ramp([
                        (0,shade),(0.19,gold),(0.25,shade),(0.49,HexColor.mix(shade,source,0.44)),
                        (0.57,source),(0.59,high),(0.65,gold),(1,shade)
                    ],from:start,to:end)
                } else if light.field == .dial {
                    // Keep the glass shaded under the bezel. The warm
                    // horizon separates this material from the harder rim.
                    let dusk="#"+light.to
                    let cool=HexColor.mix(dusk,"#201C34",0.25)
                    let cream=HexColor.mix(source,"#FFF7E6",0.47)
                    shapes[light.path].gradient = .ramp([
                        (0,cool),(0.06,dusk),(0.12,HexColor.mix(dusk,source,0.44)),
                        (0.42,cream),(0.52,source),(0.90,HexColor.mix(source,dusk,0.37)),
                        (0.98,source),(1,dusk)
                    ])
                } else if light.field == .skyMirror {
                    // Attenuate the reflected cloud towards the axle.
                    shapes[light.path].gradient = .ramp([
                        (0,source+"B0"),(0.54,source+"80"),(1,"#"+light.to+"32")
                    ])
                } else if light.field == .glass {
                    // An arched pane has a dark crown under the arch, a
                    // warm band at eye level and a cooler kick at the sill.
                    let heel="#"+light.to
                    let tones:[GradientStop] = [
                        .init(offset:0,hex:HexColor.darker(source,0.43)),
                        .init(offset:0.26,hex:source),
                        .init(offset:0.64,hex:HexColor.mix(source,heel,0.84)),
                        .init(offset:0.86,hex:heel),
                        .init(offset:1,hex:HexColor.mix(heel,source,0.35))]
                    shapes[light.path].gradient=Gradient(stops:tones,start:Vec2(0.5,0),end:Vec2(0.5,1))
                } else if light.field == .reflection {
                    // Leave the joints and grain visible at the broken end
                    // of each reflection, even on an opaque scenery layer.
                    let end="#"+light.to
                    let tones:[GradientStop] = [
                        .init(offset:0,hex:source),
                        .init(offset:0.24,hex:HexColor.mix(source,end,0.18)+"E8"),
                        .init(offset:0.66,hex:HexColor.mix(source,end,0.62)+"84"),
                        .init(offset:1,hex:end+"00")]
                    shapes[light.path].gradient=Gradient(stops:tones,start:Vec2(0.5,0),end:Vec2(0.5,1))
                } else if light.field == .lantern || light.field == .beacon {
                    // Scattered light behind the metalwork. Keep a warm
                    // shoulder at the glass and a long, fading outer skirt.
                    let rim="#"+light.to
                    let centre=Vec2(0.5,0.5)
                    shapes[light.path].gradient=Gradient(stops:[
                        .init(offset:0,hex:source+"D2"),
                        .init(offset:0.20,hex:source+"A6"),
                        .init(offset:0.33,hex:HexColor.mix(source,rim,0.54)+"71"),
                        .init(offset:0.53,hex:rim+"3B"),
                        .init(offset:0.79,hex:rim+"0C"),
                        .init(offset:1,hex:rim+"00")],
                        start:centre,end:centre,radial:true,radius:0.5)
                } else if light.field == .pool {
                    shapes[light.path].gradient=Gradient(stops:[.init(offset:0,hex:source+"84"),
                        .init(offset:0.55,hex:"#"+light.to+"42"),.init(offset:1,hex:"#"+light.to+"00")],
                        start:Vec2(0.5,0.5),end:Vec2(0.5,0.5),radial:true,radius:0.5)
                } else if light.field == .glow {
                    // Keep a translucent wash on a plane of its own. The normal
                    // topmost-contour rule then still holds inside every layer.
                    guard shapes.count == 1 else { throw invalid("光晕需要独立图层") }
                    let centre=Vec2(0.5,0.5)
                    shapes[light.path].gradient=Gradient(stops:[.init(offset:0,hex:source),
                        .init(offset:1,hex:"#"+light.to+"00")],start:centre,end:centre,radial:true,radius:0.5)
                } else if light.field == .vertical || light.field == .mountain || light.field == .terrace || light.field == .district || light.field == .towers || light.field == .auditorium || light.field == .pendant ||
                            light.field == .sconces || light.field == .inlay || light.field == .stationBeam {
                    // A free-angle gradient spans the diagonal. These bands
                    // must meet exactly even on an extremely wide canvas.
                    shapes[light.path].gradient=Gradient(stops:[.init(offset:0,hex:source),
                        .init(offset:1,hex:"#"+light.to)],start:Vec2(0.5,0),end:Vec2(0.5,1))
                } else {
                    shapes[light.path].gradient=Gradient(fromHex:source,toHex:"#"+light.to,angleDeg:Double(light.angle))
                }
            }
            if let patch=piece.surface {
                // Re-open the expanded plate at its recorded resolution.
                // A detail must be on the declared support, never free
                // floating art or an attribute of an unrelated landmark.
                guard piece.depth == .mid,piece.foreground != true,piece.motion==nil,
                      (piece.opacity ?? 100)==100,piece.name != landmark,index>0,
                      pieces[index-1].name==patch.source,pieces[index-1].depth == .mid,
                      let source=result.last,source.name==patch.source,let base=source.art,
                      base.shapes.indices.contains(patch.support),
                      (0...1920).contains(patch.x),(0...1080).contains(patch.y),
                      DirectorDrawing.Retouch.paintCoverage(.init(shapes:[base.shapes[patch.support]]),tolerance:0)(patch.origin)
                else { throw invalid("材质细节必须贴在所属中景的可见表面上") }
                let placed=patch.place(.init(shapes:shapes))
                guard placed.bounds.width>8,placed.bounds.height>8,let first=placed.shapes.first,
                      DirectorDrawing.Retouch.paintCoverage(.init(shapes:[first]),tolerance:0)(patch.origin)
                else { throw invalid("材质细节与所属表面错位") }
                shapes=placed.shapes
            }
            let foreground = piece.foreground == true
            // A hollow, overhanging or diagonal plate may span the whole
            // frame. On a commissioned depth stack use its actual alpha at
            // the performance marks in measureProduction, not its extent.
            let measured=issuedInk==true && piece.depth == .near && landmark != nil
            if foreground && !measured {
                let bounds = art.bounds
                guard (bounds.maxX <= 400 || bounds.minX >= 1520 || bounds.minY >= 900) else {
                    throw invalid("\(which)标了 foreground，但前景只能窄贴画面一侧，或压在 y 不小于 900 的底部",planes:true)
                }
            }
            let towers=issuedInk != true && lights.first?.field == .towers && piece.depth == .far && piece.paths.count==35
            if towers { DirectorSetDrawing.divideTowerGlass(&shapes) }
            let inlay=lights.first { $0.path==19 && ($0.field == .sconces || $0.field == .inlay) }
            var house=false
            if issuedInk != true,lights.first?.field == .auditorium,let inlay,piece.depth == .far,piece.paths.count==40 {
                house=DirectorSetDrawing.finishHouse(&shapes,light:"#"+inlay.to,lit:inlay.field == .sconces)
            }
            if let bands=piece.washes {
                guard bands.count<=32,shapes.count==piece.paths.count else {
                    throw DirectionFailure("渐变笔组超限或原路径数发生变化。")
                }
                var painted=Set<Int>()
                for band in bands {
                    for spot in try band.indices(shapes.count) {
                        guard painted.insert(spot).inserted else { throw DirectionFailure("不能给同一笔重复设置 wash。") }
                        try band.wash.paint(&shapes[spot],scene:true)
                    }
                }
            }
            var layer = DirectorStage.vector(piece.name,shapes,foreground ? 400+index : -899+index)
            layer.tags.append("film-original-set")
            if issuedInk==true { layer.tags.append("film-direct-ink") }
            if let depth=piece.depth { layer.tags.append("film-design-depth:"+depth.rawValue) }
            if piece.name==landmark { layer.tags.append("film-design-landmark") }
            if piece.inserts?.isEmpty==false { layer.tags.append("film-ink-detail") }
            if let transit=piece.transit {
                layer.tags.append("film-transit:"+transit.kind.rawValue)
            }
            if let patch=piece.surface { layer.tags.append("film-design-surface:"+patch.kind.rawValue) }
            if let wall=piece.building {
                guard piece.depth == .mid,piece.foreground != true,(piece.opacity ?? 100)==100,
                      wall.panes.count==4,Set(wall.panes).count==4,wall.panes.allSatisfy(shapes.indices.contains),
                      piece.cutouts?.isEmpty != false,piece.lampOn==nil,piece.transit==nil,
                      piece.motion==nil,piece.surface==nil else {
                    throw DirectionFailure("建筑需要独立中景层，保留原有门窗。")
                }
                layer.tags.append("film-design-building:"+wall.kind.rawValue)
            }
            // Wash fields identify brush planes after the compact
            // layout has been expanded. Freehand plates need no inference
            // from a location name, colour or number of contours.
            if lights.first?.field == .lantern { layer.tags.append("film-design-lantern") }
            if lights.first?.field == .stationBeam,lights.first?.path==0,(26...38).contains(piece.paths.count) {
                layer.tags.append("film-design-station-beam")
            }
            if lights.first?.field == .pendant,lights.first?.path==5,[14,18].contains(piece.paths.count) {
                layer.tags.append("film-design-pendant")
                if piece.paths.count==18 { layer.tags.append("film-design-pendant-mounted") }
            }
            if lights.first?.field == .beacon { layer.tags.append("film-design-beacon") }
            if lights.first?.field == .mountain { layer.tags.append("film-design-mountain") }
            if lights.first?.field == .auditorium,piece.depth == .far,piece.paths.count==40 {
                layer.tags.append("film-design-auditorium")
                if house {
                    layer.tags.append("film-design-velvet")
                    if inlay?.field == .sconces { layer.tags.append("film-design-sconces") }
                }
            }
            if lights.first?.field == .terrace || lights.first?.field == .district { layer.tags.append("film-design-terrace") }
            if lights.first?.field == .district,piece.depth == .far,foreground==false,
               piece.motion==nil,!towers,piece.cutouts?.isEmpty != false,[35,40].contains(piece.paths.count) {
                layer.tags.append("film-design-district")
            }
            if towers {
                layer.tags.append("film-design-towers")
            }
            if let opacity = piece.opacity {
                guard (10...100).contains(opacity) else { throw invalid("\(which)的 opacity 须是 10–100 的整数百分比",planes:true) }
                if opacity < 100 {
                    layer.anim.opacity.setKey(time:0,value:Double(opacity)/100,easing:.linear)
                }
            }
            if foreground { layer.tags.append("film-original-foreground") }
            if let openings = piece.cutouts,!openings.isEmpty {
                guard foreground,openings.count <= 4,
                      openings.allSatisfy({ Self.usableContour($0) && Self.insideOpening($0,in:art.bounds) })
                else { throw invalid("\(which)的 cutouts 要求 1–4 条位于前景内的闭合轮廓") }
                let cut = DirectorPart(piece.name,0,0,openings.joined(separator:"\n")).art
                var matte = DirectorStage.vector(piece.name+" · 开孔",cut.shapes,layer.order)
                matte.visible = false
                matte.tags = ["film-set-cutout"]
                layer.installMaskStack([MaskStencil(source:matte.id,operation:.subtract)])
                result.append(matte)
            }
            result.append(layer)
        }
        for layerName in focus.foreground.union(focus.background) {
            let near = focus.foreground.contains(layerName)
            guard result.contains(where:{ layer in
                let b = layer.bounds
                return layer.name == layerName && layer.tags.contains("film-original-set") &&
                    layer.tags.contains("film-original-foreground") == near &&
                    b.minX < 1920 && b.maxX > 0 && b.minY < 1080 && b.maxY > 0
            }) else { throw invalid("请按要求分别绘制画幅内的具名移焦层，保留层名与前后景位置") }
        }
        if requiresFocusForeground, !result.contains(where: Self.visibleForeground) {
            throw invalid("前景移焦需要至少一层在画幅内可见、贴边或贴底的独立 foreground 原画")
        }
        return result
    }
}


extension DirectorScenery {
    /// Source-only native staging diagnostics, not a rendered pixel/
    /// semantics or art-quality score. No attachments or reference images.
    struct ProductionEvidence: Equatable {
        let far:Int
        let mid:Int
        let near:Int
        let landmark:Int
        let markCount:Int
    }

    /// A model may qualify a fixture with its location (站台铜钟
    /// versus 铜钟). Match the named, visible landmark only. Do not
    /// suppress unrelated details or physical props held by the cast.
    func showsLandmark(_ prop:String) -> Bool {
        guard let landmark,!prop.isEmpty,
              landmark==prop || (prop.count>=2 && landmark.hasSuffix(prop)),
              let layer=pieces.first(where:{ $0.name==landmark && (issuedInk==true || $0.depth == .mid) }) else { return false }
        return layer.foreground != true && (layer.opacity ?? 100)>=20
    }

    static let productionInstructions = """
    For original art refinement, design ONE distinct establishing composition for this location's cited beats, not a generic background. Add top-level "landmark", the exact title of one visible piece that carries the main place feature of this story. Choose its depth yourself. Put "depth":"far", "mid" or "near" on EVERY piece. Use only the depths this composition needs, in back-to-front order. Convey space through the actual silhouettes, values, material and overlap. The landmark must have several visible differently painted facets, not a flat screen-filling field. For every listed mark, draw the actual load-bearing surface behind the feet on a mid layer or a non-foreground near layer. It must be visible at every requested position, including along the travel. Do not leave the actor standing on the far layer, bare background or a foreground border. Keep the silhouette space open above it. Only a near piece may have foreground:true; keep any such piece clear of the actor's mark corridor and use real openings if needed. A near piece below the action may remain behind the actors. Follow the shot light cues and shared visual design, carrying these into native contour gradients and shadow/highlight planes. Do not manufacture text or repeated clones to satisfy layer counts. Paint the landmark with several adjoining value planes. Check the intended occlusion of each layer after the final paint.
    """

    // Tenths preserve both the 19.2 px stage unit and the exact
    // midpoint of an odd span without rounding it to an actor mark.
    struct FootProbe:Hashable,Sendable {
        let tenths:Int
        let y:Int?
        var x:Double { Double(tenths)/10 }
        var label:String {
            if let y { return "[\(x),\(y)]" }
            return "x=\(x) (y 846 / 876 / 906)"
        }
    }
    struct Landing:Sendable {
        let cut:Range<Int>
        let paths:[(start:Double,end:Double,y:Int)]
    }
    struct Registration {
        var marks=[String:[Int]]()
        var feet=[String:[FootProbe]]()
        var landings=[String:[Landing]]()
    }
    static func registration(board:DirectorBoard,places:[String],brief:String,
                             using plan:[FilmSceneContinuity.Staging]?=nil,cuts:[Range<Int>]?=nil) throws -> Registration {
        let staging=try plan ?? FilmSceneContinuity.plan(board,brief:brief,places:places)
        guard staging.count==places.count else { throw DirectionFailure("场地和镜头站位不对应。") }
        var values=[String:Set<Int>]()
        var feet=[String:Set<FootProbe>]()
        var landings=[String:[Landing]]()
        for i in places.indices {
            let row=staging[i],name=places[i]
            var paths=[(start:Double,end:Double,y:Int)]()
            for (j,pair) in zip(row.start,row.end).enumerated() {
                let (a,b)=pair
                guard (0...100).contains(a),(0...100).contains(b) else {
                    throw DirectionFailure("第 \(i+1) 镜落点不在舞台范围内。")
                }
                values[name,default:[]].formUnion([a,(a+b)/2,b])
                if board.issuedFloors {
                    guard let ys=row.floorY,ys.indices.contains(j) else {
                        throw DirectionFailure("第 \(i+1) 镜未给出演员 \(j) 的落地纵坐标。")
                    }
                    paths.append((Double(a)*19.2,Double(b)*19.2,ys[j]))
                    for x in [a*192,(a+b)*96,b*192] {
                        feet[name,default:[]].insert(.init(tenths:x,y:ys[j]))
                    }
                }
            }
            if board.measuredStageMotion,let cuts {
                guard cuts.count==places.count,cuts[i].lowerBound>=0,cuts[i].count>=2,
                      paths.count==board.cast.count else { throw DirectorInk.required }
                landings[name,default:[]].append(.init(cut:cuts[i],paths:paths))
            }
        }
        let sorted=feet.mapValues { set in set.sorted {
            $0.tenths==$1.tenths ? ($0.y ?? 0)<($1.y ?? 0) : $0.tenths<$1.tenths
        } }
        return Registration(marks:values.mapValues { $0.sorted() },feet:sorted,landings:landings)
    }

    static func productionMarks(board:DirectorBoard,places:[String],brief:String) throws -> [String:[Int]] {
        try registration(board:board,places:places,brief:brief).marks
    }

    // The character artist works in a local coordinate system. Show the
    // actual paint around each proposed root in stage coordinates before
    // any independent exposure, parallax or camera transform. These readings
    // carry no layer names, paths, prescribed colours or inferred scenery.
    struct Surround:Sendable {
        let shot:Int
        let x,y:Int
        let cells:String

        static func notes(_ readings:[Self]) -> String {
            var rows=[String](),seen=Set<String>()
            for item in readings.sorted(by:{ $0.shot<$1.shot }) {
                guard seen.insert(item.cells).inserted else { continue }
                rows.append("s\(item.shot) at \(item.x),\(item.y)  "+item.cells)
                if rows.count==5 { break }
            }
            guard !rows.isEmpty else { return "" }
            return """

            Measured set paint (reference only). At the midpoint of this actor's stage marks, base plates before motion/camera. Each line is a small colour map BEHIND the drawing. Rows from 420, 250, 80 px above ground. Within each row read screen left to right at offsets -72,0,+72. Hex with optional /percentage of foreground blocking that sample. A dash is outside the canvas. Identical readings shown once.
            \(rows.joined(separator:"\n"))
            Judge your silhouette against those values, keeping the same design between cuts. Choose where to separate edges, lose them into shade, or carry borrowed colour. The samples are neither a palette requirement nor drawing coordinates.
            """
        }
    }

    func readSurroundings(_ landings:[Landing],shots:[Int]) throws -> [Int:[Surround]] {
        guard issuedInk==true,!landings.isEmpty else { return [:] }
        guard landings.count==shots.count else { throw DirectorInk.required }
        let plates=try productionPlates(layers())
        let base=HexColor.parse(background)
        func sample(_ p:Vec2) -> String {
            guard (0..<1920).contains(p.x),(0..<1080).contains(p.y) else { return "-" }
            var r=base.r,g=base.g,b=base.b,remaining=1.0
            for layer in plates {
                guard let (_,ink)=layer.hit(p) else { continue }
                let a=layer.opacity*ink.a
                if layer.foreground { remaining *= 1-a; continue }
                r+=(ink.r-r)*a
                g+=(ink.g-g)*a
                b+=(ink.b-b)*a
            }
            let mask=Int(((1-remaining)*100).rounded())
            let rgb=[r,g,b].map { Int(($0*255).rounded()) }
            return String(DirectorCelPaint.colour(rgb).dropFirst())+(mask>0 ? "/\(mask)" : "")
        }
        var result=[Int:[Surround]]()
        for (j,site) in landings.enumerated() {
            try Task.checkCancellation()
            for (who,mark) in site.paths.enumerated() {
                let x=(mark.start+mark.end)*0.5
                var rows=[String]()
                for h in [420,250,80] {
                    let y=Double(mark.y-h)
                    let strip=[x-72,x,x+72].map { sample(Vec2($0,y)) }
                    rows.append(strip.joined(separator:" "))
                }
                let entry=Surround(shot:shots[j],x:Int(x.rounded()),y:mark.y,cells:rows.joined(separator:" | "))
                result[who,default:[]].append(entry)
            }
        }
        return result
    }

    static func aerialPerspective(_ layers:[Layer],look:DirectorBoard.OriginalLook) -> [Layer] {
        guard let percent=look.style?.airPercent,let air=DirectorCelPaint.rgb(look.air) else { return layers }
        func mix(_ hex:String) -> String {
            guard let rgb=DirectorCelPaint.rgb(hex) else { return hex }
            let channels=(0..<3).map { i in
                (rgb[i]*(100-percent) + air[i]*percent + 50)/100
            }
            return DirectorCelPaint.colour(channels)
        }
        var result=layers
        for i in result.indices where result[i].tags.contains("film-design-depth:far") {
            // An interior has its own wall bounce and velvet self-shadow.
            if result[i].tags.contains("film-direct-ink") || result[i].tags.contains("film-design-velvet") { continue }
            guard var art=result[i].art else { continue }
            for j in art.shapes.indices {
                var shape=art.shapes[j]
                // Preserve explicit fields including the transparent rim of a glow.
                if var gradient=shape.gradient {
                    guard gradient.stops == nil else { continue }
                    gradient.fromHex=mix(gradient.fromHex)
                    gradient.toHex=mix(gradient.toHex)
                    shape.gradient=gradient
                }
                shape.fillHex=mix(shape.fillHex)
                art.shapes[j]=shape
            }
            result[i].art=art
        }
        return result
    }

    /// Compose depth on large, opaque planes only. Keep the small props,
    /// lamps, windows, cutouts and the artist's explicit lights intact.
    /// The visibility check samples both plain washes and painted stops.
    static func lightSet(_ layers:[Layer],look:DirectorBoard.OriginalLook,marks:[Int],night:Bool=false) -> [Layer] {
        guard let style=look.style,let light=DirectorCelPaint.rgb(look.light),
              let air=DirectorCelPaint.rgb(look.air),let shadow=DirectorCelPaint.rgb(look.shadow) else { return layers }
        var result=aerialPerspective(layers,look:look)
        // The set is already in painter order. Keep distant ranges quiet
        // even when both mountains belong to the same far parallax plane.
        let ridges=layers.indices.filter { layers[$0].tags.contains("film-design-mountain") }
        let angle:Double
        switch look.key {
        case .upperLeft: angle=42
        case .upperRight: angle=138
        default: angle=90
        }
        // Keep the same production budget for an optional district
        // pass as for grading. Straight inlay polygons have a known
        // point cost. Reserve the original art, including mask holes.
        var streetRoom=0
        if result.contains(where:{ $0.tags.contains("film-design-district") }) {
            streetRoom=24_000
            for plate in result {
                if let art=plate.art {
                    for shape in art.shapes {
                        for path in HTMExport.flatten(shape.commands) { streetRoom-=path.count }
                    }
                }
            }
        }
        for i in result.indices {
            let layer=result[i]
            guard !layer.tags.contains("film-direct-ink"),layer.tags.contains("film-original-set"),
                  layer.anim.opacity.value(at:0)==1,var art=layer.art else { continue }
            let far=layer.tags.contains("film-design-depth:far")
            let near=layer.tags.contains("film-design-depth:near")
            let mid=layer.tags.contains("film-design-depth:mid")
            guard near || mid || far else { continue }
            for j in art.shapes.indices {
                let shape=art.shapes[j],b=VectorArt.computeBounds([shape])
                guard shape.gradient==nil,shape.opacity==1,b.width>=160,b.height>=70,
                      b.width*b.height>=32_000,let base=DirectorCelPaint.rgb(shape.fillHex) else { continue }
                func mix(_ tint:[Int],_ percent:Int) -> String {
                    DirectorCelPaint.colour((0..<3).map { c in
                        (base[c]*(100-percent)+tint[c]*percent+50)/100
                    })
                }
                let behind=mid && b.minY<560 && b.maxY>300 && marks.contains { mark in
                    let x=Double(mark)*19.2
                    return x>=b.minX && x<=b.maxX
                }
                let fill:Gradient
                switch style {
                case .anime:
                    guard look.key != .diffuse else { continue }
                    // Soft skylight on sun-facing planes. Separate the actor
                    // corridor from the richer, darker foreground.
                    fill=Gradient(fromHex:mix(light,behind ? 15 : 8),toHex:mix(near ? shadow : air,near ? 22 : 6),angleDeg:angle)
                case .comic:
                    // Keep unlit facets flat, with decisive value grouping.
                    let luma=(21*base[0]+72*base[1]+7*base[2])/100
                    if !far {
                        let dark=shadow.map { $0*2/5 }
                        art.shapes[j].fillHex=luma<100 && !behind ? mix(dark,30) : mix(light,behind ? 12 : 6)
                    }
                    continue
                case .ink:
                    // Distant silhouettes dissolve at the foot. The near
                    // plane instead gathers pigment toward the lower edge.
                    fill=Gradient(fromHex:mix(near ? air : light,far ? 6 : 3),
                                  toHex:mix(near ? shadow : air,far ? 42 : (near ? 32 : 20)),angleDeg:90)
                }
                art.shapes[j].gradient=fill
            }
            if far {
                var distance=0.25
                if ridges.count>1,let rank=ridges.firstIndex(of:i) {
                    distance=1-Double(rank)/Double(ridges.count-1)
                }
                DirectorSetDrawing.finishLandscape(&art,tags:layer.tags,look:look,distance:distance)
                DirectorSetDrawing.finishClouds(&art,look:look)
                if layer.tags.contains("film-design-district"),streetRoom>0 {
                    let added=DirectorSetDrawing.finishDistrict(&art,look:look,night:night,marks:marks,room:streetRoom)
                    if added>0 {
                        streetRoom-=added
                        result[i].tags.append("film-district-ink")
                    }
                }
            } else if DirectorSetDrawing.separatePine(&art,marks:marks,look:look) {
                result[i].tags.append("film-design-pine-haze")
            }
            result[i].art=art
        }
        return result
    }

    func checkSurfaceCues(_ board:DirectorBoard,places:[String],location:String) throws {
        let local=zip(places,board.shots).compactMap { place,shot in place==location ? shot : nil }
        do {
            if issuedInk==true || pieces.contains(where:{ $0.inserts != nil }) || !pieces.contains(where:{
                $0.lights?.contains(where:{ $0.field != nil })==true
            }) { try checkInserts(local:local) }
            try checkGaze(local:local)
        } catch let issue as DirectionFailure where issuedInk==true {
            let slots=local.indices.filter { local[$0].lens==DirectorBoard.DetailLens.fixture.rawValue }.map { $0+1 }
            throw DirectionFailure(issue.message,redraw:.targets(slots,local.map { $0.moves.count }))
        }
        if issuedInk==true { try checkPaintedFocus(local) }
        let sites=pieces.compactMap(\.surface)
        guard sites.count<=1 else { throw DirectionFailure("每个场地最多一处 paint.mark 细节。") }
        for i in places.indices where places[i]==location && board.shots.indices.contains(i) {
            guard let kind=DirectorBoard.DetailLens(rawValue:board.shots[i].lens)?.mark else { continue }
            guard sites.first?.kind==kind else {
                throw DirectionFailure("物件特写缺少对应痕迹，请在对应材质的 paint.mark 中写 kind 为 "+kind.rawValue+"，以及 x 和 trace。")
            }
        }
    }

    // A distant light may subtend only a few pixels. Keep the set's
    // midground landmark and all its readability checks independent.
    var lightSource:Piece? {
        pieces.first { $0.lampOn != nil && ($0.name==landmark || $0.lights?.first?.field == .beacon) }
    }
    var watchedPiece:Piece? {
        pieces.first { $0.watch?.isEmpty == false }
    }

    func checkSetCues(shots:Int,fresh:Bool=false) throws {
        guard pieces.filter({ $0.watch?.isEmpty == false }).count<=1 else {
            throw DirectionFailure("每个地点只在一件注视对象上写 paint.watch")
        }
        var invalidTracks=[Int](),reasons=[String]()
        for (i,item) in pieces.enumerated() {
            if let attachment=item.attachment {
                guard let track=item.movement else { throw DirectorInk.required }
                try attachment.validate(count:item.paths.count,whole:track.run==nil)
            }
            if let track=item.movement {
                guard item.motion==nil,item.transit==nil,item.ticks==nil,item.lampOn==nil,
                      item.surface==nil,item.building==nil,item.cutouts?.isEmpty != false else {
                    throw DirectionFailure("运动色层请单独分层，不要把带镂空的遮片与运动路径混合。")
                }
                do {
                    guard track.opacity==nil,track.overEyes==nil else { throw DirectionFailure("场景层不能在 movement 内写 opacity 或 overEyes。") }
                    try track.checkBinding(item.paths,shots:shots,attachment:item.attachment)
                    if fresh { try track.requireMountDecision() }
                    try checkJoins(i)
                } catch let issue as DirectionFailure {
                    invalidTracks.append(i)
                    reasons.append("layer \(i) · "+issue.message)
                }
            }
            if let lane=item.transit {
                guard item.depth == .mid,item.foreground != true,(item.opacity ?? 100)==100,
                      item.motion==nil,item.surface==nil,(1...1080).contains(lane.contact) else {
                    throw DirectionFailure("轨道、列车、渡轮各使用独立的不透明中景层。")
                }
                if let travel=lane.travel {
                    let last=travel.last ?? travel.first
                    guard lane.kind != .tracks,travel.first>=1,last>=travel.first,last<=shots else {
                        throw DirectionFailure("paint.travel 仅用于列车或渡轮，first 和 last 为依次递增或相同的本场镜号，范围为 1 到 \(shots)。")
                    }
                }
            }
            if let ticks=item.ticks,!ticks.isEmpty {
                guard item.name==landmark,item.depth == .mid,item.motion==nil,
                      item.lights?.contains(where:{ $0.field == .dial })==true,
                      ticks.count<=shots,ticks.count<=12,
                      zip(ticks,ticks.dropFirst()).allSatisfy({ $0.shot<$1.shot }),
                      ticks.allSatisfy({ $0.shot>=1 && $0.shot<=shots && (-60...60).contains($0.minutes) &&
                          $0.minutes != 0 && (15...85).contains($0.peak ?? 45) }) else {
                    throw DirectionFailure("paint.ticks 仅用于中景主钟。按本场镜号从 1 起递增，最多 12 项，每镜一次。minutes 为 -60 到 60 之间的非零整数，peak 取 15 至 85。")
                }
            }
            guard let watching=item.watch,!watching.isEmpty else { continue }
            let main=item.name==landmark && item.depth == .mid &&
                item.lights?.contains(where:{ $0.field == .lantern || $0.field == .dial })==true
            guard main || item.lights?.first?.field == .beacon || item.building != nil,
                  watching.count<=shots,Set(watching).count==watching.count,
                  watching.allSatisfy({ $0>=1 && $0<=shots }) else {
                throw DirectionFailure("仅建筑窗户、主灯、主钟或远灯 beacon 可写 paint.watch，值为人物注视它的本场镜号数组，镜号从 1 开始且不能重复")
            }
        }
        if !invalidTracks.isEmpty {
            throw DirectionFailure(reasons.joined(separator:"\n"),redraw:.track(invalidTracks,shots))
        }
        let rows=pieces.compactMap { $0.building?.ignite }
        guard rows.count<=1,rows.allSatisfy({ $0>=1 && $0<=shots }) else {
            throw DirectionFailure("仅一栋建筑可以逐窗亮灯。paint.ignite 填本场镜号，取 1 至 "+String(shots)+"。")
        }
        let cues=pieces.filter { $0.lampOn != nil }
        guard !cues.isEmpty else { return }
        guard let source=lightSource,
              let number=source.lampOn,number>=1,number<=shots,
              source.lights?.first?.field == .lantern || source.lights?.first?.field == .beacon,
              cues.allSatisfy({ $0.lampOn==number &&
                  ($0.name==source.name || $0.motion == .shimmer || $0.lights?.first?.field == .glow) }) else {
            throw DirectionFailure("点灯时间 paint.ignite 须为本场第几镜（1 至 "+String(shots)+"），仅写在一件主灯或远灯 beacon 的 paint 内")
        }
    }

    func productionEvidence(marks:[Int],requiresFocusForeground:Bool = false,
                            focus:FocusLayers = .init(),ground:[FootProbe] = [],landings:[Landing] = []) throws -> ProductionEvidence {
        var native=try layers(requiresFocusForeground:requiresFocusForeground,focus:focus)
        let evidence=try measureProduction(native,marks:marks,ground:ground)
        if issuedInk==true,!landings.isEmpty,pieces.contains(where:{ $0.movement != nil }) {
            let clock=FrameClock(nominal:24)
            try animateInk(in:&native,shots:landings.map(\.cut),clock:clock)
            try checkMovingSupport(native,landings:landings,clock:clock)
        }
        return evidence
    }

    // Character readback and scenery visibility must grade the same
    // signed gradient, including intermediate stops and transparency.
    struct ProductionContour {
        let bounds:Rect
        let lines:[[Vec2]]
        let commands:[PathCommand]
        let opacity:Double
        let base:HexColor.RGBA
        let end:HexColor.RGBA?
        let direction:Vec2
        let radial:Bool
        let stops:[(Double,HexColor.RGBA)]
        let startPoint,endPoint:Vec2?
        let radius:Double
        let pigmentBox:Rect

        init(_ shape:VectorShape) {
            pigmentBox=shape.gradient?.stops==nil ? .zero : DirectorInk.paintBox([shape])
            startPoint=shape.gradient?.start
            endPoint=shape.gradient?.end
            radius=shape.gradient?.radius ?? 0.5
            opacity=shape.opacity
            bounds=VectorArt.computeBounds([shape])
            commands=shape.commands
            lines=HTMExport.flatten(commands)
            base=HexColor.parse(shape.gradient?.fromHex ?? shape.fillHex)
            end=shape.gradient.map { HexColor.parse($0.toHex) }
            radial=shape.gradient?.isRadial == true
            stops=shape.gradient?.stops?.map { ($0.offset,HexColor.parse($0.hex)) } ?? []
            let a=(shape.gradient?.angleDeg ?? 0)*Angle.deg2rad
            direction=Vec2(cos(a),sin(a))
        }

        var points:Int { lines.reduce(0) { $0+$1.count } }

        func contains(_ p:Vec2) -> Bool {
            guard p.x>=bounds.minX,p.x<=bounds.maxX,p.y>=bounds.minY,p.y<=bounds.maxY else { return false }
            var winding=0
            for line in lines {
                for (a,b) in zip(line,line.dropFirst()) {
                    if a.y<=p.y,b.y>p.y,(b.x-a.x)*(p.y-a.y)-(p.x-a.x)*(b.y-a.y)>0 { winding += 1 }
                    if b.y<=p.y,a.y>p.y,(b.x-a.x)*(p.y-a.y)-(p.x-a.x)*(b.y-a.y)<0 { winding -= 1 }
                }
            }
            return winding != 0
        }

        func color(_ p:Vec2) -> HexColor.RGBA {
            guard let end else { return base }
            // Conservative coarse paint sampling; clip and geometry are native.
            // This deliberately does not claim a Metal gradient/pixel match.
            let field=pigmentBox.isEmpty ? bounds : pigmentBox
            let u=(p.x-field.minX)/max(1e-6,field.width)-0.5
            let v=(p.y-field.minY)/max(1e-6,field.height)-0.5
            let t:Double
            if let start=startPoint,let finish=endPoint,!stops.isEmpty {
                let d=Vec2(u+0.5,v+0.5)-start
                let axis=finish-start
                t=radial ? min(1,d.length/max(1e-9,radius)) : min(1,max(0,d.dot(axis)/max(1e-20,axis.dot(axis))))
            } else {
                t=radial ? min(1,2*hypot(u,v)) :
                    min(1,max(0,0.5+(u*direction.x+v*direction.y)/max(1,abs(direction.x)+abs(direction.y))))
            }
            var a=base,b=end,blend=t
            // Two authored keys at one position form a hard boundary.
            // At the shared coordinate the later colour owns the edge.
            if stops.count>2,let i=stops.dropFirst().firstIndex(where:{ $0.0>t }) {
                let lo=stops[i-1],hi=stops[i]
                a=lo.1
                b=hi.1
                blend=max(0,min(1,(t-lo.0)/max(1e-9,hi.0-lo.0)))
            }
            return .init(r:a.r+(b.r-a.r)*blend,g:a.g+(b.g-a.g)*blend,
                         b:a.b+(b.b-a.b)*blend,a:a.a+(b.a-a.a)*blend)
        }
    }

    // Occlusion during a movement is independent of foot support.
    // Use the same per-point tracks and the same layer order as the
    // native stage. An observation is a question for the artist only.
    struct MotionRead {
        struct Exposure {
            let cut,frame,percent,solid,clear:Int
            let bounds:Rect
            let covers:[[Int]:Int]
            var value:Int { 100*clear/max(1,solid) }
        }
        let source,slot:Int
        let run:Range<Int>
        let readings:[Exposure]
        let focus:Exposure
        let layers:[Layer]
        var best:Int { readings.map(\.value).max() ?? 100 }
    }

    private func readMotion(_ frame:[ProductionPiece],slot:Int,run:Range<Int>,
                            cut:Int,at:Int,percent:Int) throws -> MotionRead.Exposure? {
        guard frame.indices.contains(slot),!run.isEmpty,
              run.upperBound<=frame[slot].ink.count else { return nil }
        let own=frame[slot]
        let extent=own.ink[run].reduce(own.ink[run.lowerBound].bounds) { $0.union($1.bounds) }
        let b=Rect(minX:max(0,extent.minX),minY:max(0,extent.minY),
                   maxX:min(1920,extent.maxX),maxY:min(1080,extent.maxY))
        guard b.width>=4,b.height>=4 else { return nil }
        let nx=b.width>=b.height ? 21 : 13,ny=b.width>=b.height ? 13 : 21
        var solid=0,clear=0,hidden=[[Int]:Int]()
        for j in 0..<ny {
            try Task.checkCancellation()
            let y=b.minY+b.height*(Double(j)+0.5)/Double(ny)
            for i in 0..<nx {
                let x=b.minX+b.width*(Double(i)+0.5)/Double(nx)
                let p=Vec2(x,y)
                guard !own.holes.contains(where:{ $0.contains(p) }) else { continue }
                var alpha=0.0
                for row in run.reversed() where own.ink[row].contains(p) {
                    let m=own.ink[row]
                    alpha+=(1-alpha)*m.color(p).a*m.opacity
                    if alpha>=1 { break }
                }
                guard alpha*own.opacity>=0.15 else { continue }
                solid+=1
                var through=1.0
                for row in run.upperBound..<own.ink.count where own.ink[row].contains(p) {
                    let m=own.ink[row]
                    through*=1-m.color(p).a*m.opacity
                }
                var hits=[[Int]]()
                // Record successive covering layers as removing just the
                // first one may still leave a second opaque contour.
                for k in (slot+1)..<frame.count {
                    guard let (row,c)=frame[k].hit(p) else { continue }
                    let a=c.a*frame[k].opacity
                    through*=1-a
                    if a>0.30 { hits.append([k,row]) }
                }
                if through>=0.25 { clear+=1 }
                else { for hit in hits { hidden[hit,default:0]+=1 } }
            }
        }
        guard solid>=12 else { return nil }
        return .init(cut:cut,frame:at,percent:percent,solid:solid,clear:clear,bounds:b,covers:hidden)
    }

    // Reuse the exact point tracks of this shot when checking a new
    // static foreground. Form edits cannot touch a moving layer.
    private func motionFrame(_ rest:[ProductionPiece],live:[Layer],at:Int) throws -> [ProductionPiece] {
        guard live.map(\.name)==rest.map(\.name) else { throw DirectorInk.required }
        let time=Double(at)/FrameClock(nominal:24).rate
        var frame=rest
        for k in live.indices where live[k].hasPointKeys {
            guard let art=live[k].vectorArt(at:time) else { throw DirectorInk.required }
            let r=rest[k]
            frame[k]=ProductionPiece(name:r.name,depth:r.depth,foreground:r.foreground,
                                     opacity:live[k].anim.opacity.value(at:time),
                                     ink:art.shapes.map(ProductionContour.init),holes:r.holes)
        }
        return frame
    }

    /// The director specifies both the instant of the reveal and how
    /// much must be visible. Compare identical stage samples, including
    /// the alpha and cutouts of any remaining intervening planes.
    func checkReveal(_ motion:MotionRead,sample:Int,minimum:Int) throws -> String {
        guard motion.readings.indices.contains(sample),(0...100).contains(minimum) else {
            throw DirectionFailure("reveal 请给 [取样编号,最低可见百分比]。编号 0…\(motion.readings.count-1)，百分比 0…100。")
        }
        let before=motion.readings[sample]
        let original=try productionPlates(layers(),requireDepth:false)
        let frame=try motionFrame(original,live:motion.layers,at:before.frame)
        guard let after=try readMotion(frame,slot:motion.slot,run:motion.run,cut:before.cut,
                                       at:before.frame,percent:before.percent),
              before.bounds==after.bounds,before.solid==after.solid else { throw DirectorInk.required }
        let result="局部第 \(before.cut) 镜 \(before.percent)% 处，运动主体可见采样 \(before.clear)/\(before.solid) → \(after.clear)/\(after.solid)"
        #if ANIMUSE_GLM_LIVE
        print("Online reveal check · frame \(before.frame) · \(before.clear) → \(after.clear) of \(after.solid) · issued minimum \(minimum)%")
        #endif
        guard after.value>=minimum else {
            throw DirectionFailure(result+"，改稿后为 \(after.value)%，未达到你指定的 \(minimum)%。请检查所有遮挡层，按原编号重新提交完整复核决定，运动轨迹保持锁定。")
        }
        return result
    }

    private func movingCovers(_ native:[Layer],rest:[ProductionPiece],cuts:[Range<Int>]) throws -> [MotionRead] {
        guard !cuts.isEmpty,let last=cuts.last,last.upperBound>0,
              pieces.contains(where:{ $0.movement != nil }) else { return [] }
        let clock=FrameClock(nominal:24)
        var layers=native
        try animateInk(in:&layers,shots:cuts,clock:clock)
        let live=layers.filter { $0.tags.contains("film-original-set") }.sorted { $0.order<$1.order }
        guard live.map(\.name)==rest.map(\.name) else { throw DirectorInk.required }
        var results=[MotionRead](),budget=72
        for source in pieces.indices {
            guard let motion=pieces[source].movement,
                  let slot=rest.firstIndex(where:{ $0.name==pieces[source].name }),
                  rest[slot].ink.count==pieces[source].paths.count else { continue }
            let run=try motion.indices(rest[slot].ink.count)
            for number in Set(motion.keys.map { $0[0] }).sorted() {
                guard number>0,cuts.indices.contains(number-1),budget>0 else { continue }
                let cut=cuts[number-1],n=cut.count-1
                guard n>0 else { continue }
                var stops=Set([0,n,n/4,n/2,3*n/4])
                for row in motion.keys where row[0]==number {
                    stops.insert(Int((Double(n)*Double(row[1])/100).rounded()))
                }
                guard stops.count<=budget else { continue }
                budget-=stops.count
                var readings=[MotionRead.Exposure]()
                for offset in stops.sorted() {
                    try Task.checkCancellation()
                    let at=cut.lowerBound+offset
                    let frame=try motionFrame(rest,live:live,at:at)
                    let percent=Int((Double(offset)*100/Double(n)).rounded())
                    if let item=try readMotion(frame,slot:slot,run:run,cut:number,at:at,percent:percent) {
                        readings.append(item)
                    }
                }
                #if ANIMUSE_GLM_LIVE
                print("Online moving exposure · layer \(source) shot \(number) · percent/free/solid \(readings.map { [$0.percent,$0.clear,$0.solid] })")
                #endif
                // A reveal is allowed to begin or end behind another
                // shape. Only flag a run with poor exposure across time.
                guard readings.count>=2,readings.allSatisfy({ $0.value<35 }),
                      let sample=readings.filter({ !$0.covers.isEmpty }).min(by:{
                          abs(50-$0.percent)<abs(50-$1.percent)
                      }) else { continue }
                results.append(.init(source:source,slot:slot,run:run,readings:readings,focus:sample,layers:live))
            }
        }
        return results.sorted {
            if $0.best != $1.best { return $0.best<$1.best }
            if $0.focus.cut != $1.focus.cut { return $0.focus.cut<$1.focus.cut }
            return $0.source<$1.source
        }
    }

    /// A set can have complete shading and still have a severed support
    /// or a hard vertical crop across a wide plane. Locate the author's
    /// actual contours. These measurements never prescribe a replacement.
    func inspectSetForms(_ canvas:DirectorFinish.Canvas,cuts:[Range<Int>]) throws ->
        (targets:[DirectorFinish.Form.Sample],notes:[String],coverage:[DirectorFinish.Form.Coverage],motion:MotionRead?) {
        typealias Target=DirectorFinish.Form.Sample
        guard issuedInk==true,canvas.ink == .scenery,pieces.count==canvas.layers.count else { return ([],[],[],nil) }
        let native=try layers()
        let stack=try productionPlates(native,requireDepth:false)
        var targets=[Target](),notes=[String](),anchors=Set<[Int]>()
        func visible(_ p:Vec2,_ i:Int,_ j:Int) -> Bool {
            guard p.x>0,p.x<1920,p.y>0,p.y<1080 else { return false }
            var light=1.0
            for k in stack.indices.reversed() where k>=i {
                guard let (slot,c)=stack[k].hit(p) else { continue }
                let opacity=c.a*stack[k].opacity
                if k==i { return slot==j && light*opacity>=0.20 }
                light*=1-opacity
                if light<0.20 { return false }
            }
            return false
        }
        func locate(_ name:String) -> Int? {
            guard let i=pieces.firstIndex(where:{ $0.name==name }),pieces[i].surface==nil,
                  pieces[i].movement==nil,pieces[i].cutouts?.isEmpty != false,
                  canvas.layers[i].limit>pieces[i].paths.count else { return nil }
            return i
        }
        func select(_ layer:Int,_ i:Int,_ j:Int,_ reason:String) throws {
            guard targets.count<10,stack[i].ink.indices.contains(j),
                  pieces[layer].paths.indices.contains(j),!anchors.contains([i,j]) else { return }
            let mark=stack[i].ink[j],b=mark.bounds
            guard b.width>=2,b.height>=2,b.maxX>0,b.minX<1920,b.maxY>0,b.minY<1080 else { return }
            var rows=[[Int]](),solid=0,seen=0
            for y in 0..<9 {
                try Task.checkCancellation()
                let v=b.minY+b.height*(Double(y)+0.5)/9
                var first:Int?,last=0
                for x in 0..<17 {
                    let u=b.minX+b.width*(Double(x)+0.5)/17
                    let p=Vec2(u,v)
                    guard mark.contains(p) else { continue }
                    if first==nil { first=Int(u.rounded()) }
                    last=Int(u.rounded())
                    solid+=1
                    if visible(p,i,j) { seen+=1 }
                }
                if let first { rows.append([Int(v.rounded()),first,last]) }
            }
            guard solid>0,seen>0 else { return }
            anchors.insert([i,j])
            notes.append("ID \(targets.count) "+reason)
            targets.append(.init(layer:layer,on:pieces[layer].name,row:j,axis:"y",
                bounds:[b.minX,b.minY,b.maxX,b.maxY].map { Int($0.rounded()) },
                fillPercent:100*solid/153,visiblePercent:100*seen/solid,widths:rows,path:pieces[layer].paths[j]))
        }
        let warnings=try movingCovers(native,rest:stack,cuts:cuts)
        var example:MotionRead?
        for item in warnings.prefix(4) where targets.count<5 {
            let sample=item.focus
            let reading=item.readings.map { [$0.percent,$0.clear,$0.solid] }
            let b=sample.bounds
            let box=[b.minX,b.minY,b.maxX,b.maxY].map { Int($0.rounded()) }
            let name=pieces[item.source].name
            var found=false
            let order=sample.covers.keys.sorted {
                let a=sample.covers[$0] ?? 0,b=sample.covers[$1] ?? 0
                return a==b ? $0.lexicographicallyPrecedes($1) : a>b
            }
            for pair in order.prefix(4) where targets.count<5 {
                let i=pair[0],j=pair[1],n=sample.covers[pair] ?? 0
                guard n*10>=sample.solid,let k=locate(stack[i].name) else { continue }
                try select(k,i,j,"covers \(n)/\(sample.solid) moving samples of \(name) at \(sample.percent)% in local shot \(sample.cut).")
                if anchors.contains(pair) { found=true }
            }
            if found {
                if example==nil { example=item }
                notes.append("Moving exposure · \(name), local shot \(sample.cut), [actual percent,uncovered probes,probes on the moving paint] \(reading). Stage box \(box) at \(sample.percent)%. This is before the camera crop. Use the story to judge intentional hiding.")
            }
        }
        let covers=targets.count
        // Limit connectivity to the layer the model named as the focus,
        // and to contiguous, unclipped source-space plates. A far plane
        // and a foreground cutout can look disconnected by design.
        if let name=landmark,let layer=locate(name),let i=stack.firstIndex(where:{ $0.name==name }),
           stack[i].ink.count==pieces[layer].paths.count,(2...80).contains(stack[i].ink.count),
           stack[i].ink.reduce(0,{ $0+$1.points })<=9000 {
            let shapes=DirectorPart("",0,0,pieces[layer].paths.joined(separator:"\n")).art.shapes
            if shapes.count==pieces[layer].paths.count {
                let components=try DirectorPropDrawing.Mount.connections(shapes)
                let nearest=components.filter { $0.gap.gap>=1 && $0.gap.gap<=240 }.sorted {
                    if $0.gap.gap != $1.gap.gap { return $0.gap.gap<$1.gap.gap }
                    return $0.detached<$1.detached
                }
                for item in nearest.prefix(6) where targets.count<6 {
                    let side=stack[i].ink[item.detached].bounds
                    guard max(side.width,side.height)>=16 else { continue }
                    let gap=item.gap
                    let note="focus group rows \(gap.members) is \(gap.gap) px from its largest connected group. Closest points on rows \(item.detached), \(item.attached) are \(gap.nearestOnGroup), \(gap.nearestOnBody)."
                    try select(layer,i,item.detached,note)
                    try select(layer,i,item.attached,note)
                }
            }
        }
        let islands=targets.count
        var cuts=[(Double,Int,Int,Int,Vec2,Vec2)]()
        for (i,plate) in stack.enumerated() {
            guard let k=locate(plate.name),plate.ink.count==pieces[k].paths.count else { continue }
            try Task.checkCancellation()
            for (j,mark) in plate.ink.enumerated() where mark.bounds.width>320 && mark.bounds.width>mark.bounds.height*1.4 {
                for line in mark.lines {
                    guard var a=line.last else { continue }
                    for b in line {
                        defer { a=b }
                        let span=abs(a.y-b.y)
                        guard (8...1912).contains(a.x),span>=48,abs(a.x-b.x)<=max(1,span*0.02),
                              min(a.y,b.y)<1060,max(a.y,b.y)>20 else { continue }
                        cuts.append((span,i,j,k,a,b))
                    }
                }
            }
        }
        let ranked=cuts.sorted {
            if $0.0 != $1.0 { return $0.0>$1.0 }
            return $0.1==$1.1 ? $0.2<$1.2 : $0.1<$1.1
        }
        for (_,i,j,k,a,b) in ranked.prefix(36) where targets.count<10 {
            try Task.checkCancellation()
            var exposed=0
            for step in 0..<12 {
                let q=a.lerp(b,(Double(step)+0.5)/12),d=Vec2(2,0)
                if visible(q-d,i,j) != visible(q+d,i,j) { exposed+=1 }
            }
            guard exposed>=4 else { continue }
            let span=[a.x,a.y,b.x,b.y].map { Int($0.rounded()) }
            try select(k,i,j,"vertical end inside the picture at \(span), \(exposed)/12 stations exposed.")
        }
        #if ANIMUSE_GLM_LIVE
        print("Online set form survey · \(covers) covering rows · \(islands-covers) rows near detached groups · \(targets.count-islands) upright ends exposed")
        #endif
        let coverage=try transmittedInk(stack)
        return (targets,notes,coverage,example)
    }

    /// A fully opaque radial wash can show a hard contour while its
    /// intended last colour is outside the path. Report the paint at the
    /// real edge. Only the model can choose whether that edge is wanted.
    private static func radialReadback(_ mark:ProductionContour,light:Piece.Light,
                                       name:String,alpha:[Int]) throws -> String? {
        guard let radial=light.radial,radial.count==3,light.field==nil,mark.radial,
              let centre=mark.startPoint,mark.radius>0 else { return nil }
        let b=mark.pigmentBox.isEmpty ? mark.bounds : mark.pigmentBox
        guard b.width>=0.001,b.height>=0.001 else { return nil }
        var reach=[Int](),opacity=[Int]()
        for line in mark.lines {
            try Task.checkCancellation()
            for (a,z) in zip(line,line.dropFirst()) {
                for p in [a,a.lerp(z,0.5)] where (0...1920.0).contains(p.x) && (0...1080.0).contains(p.y) {
                    let relative=Vec2((p.x-b.minX)/b.width,(p.y-b.minY)/b.height)
                    let t=relative.distance(to:centre)/mark.radius
                    guard t.isFinite else { return nil }
                    reach.append(Int((100*min(200,t)).rounded()))
                    opacity.append(Int((100*mark.color(p).a).rounded()))
                }
            }
        }
        guard let lo=reach.min(),let hi=reach.max(),let faint=opacity.min(),let dense=opacity.max() else { return nil }
        let bounds=[b.minX,b.minY,b.maxX,b.maxY].map { Int($0.rounded()) }
        return "\(name)#\(light.path) radial \(radial), bounds \(bounds), stop opacity \(alpha), edge reaches \(lo)…\(hi)% of radius, edge opacity \(faint)…\(dense)%"
    }

    /// A valid foreground silhouette can still expose the drawing
    /// behind it through low alpha. Trace actual transmission through
    /// plates in painter order. Sample the remote marks themselves so
    /// a very thin stripe is not lost on a uniform screen grid.
    private func transmittedInk(_ plates:[ProductionPiece]) throws -> [DirectorFinish.Form.Coverage] {
        typealias Target=DirectorFinish.Form.Coverage
        struct Window {
            let layer,light,plate,row:Int
            let alpha:[Int]
            var through=[String:Int]()
            var lowX=1920,lowY=1080,highX=0,highY=0
            var sampleCount=0
        }
        var candidates=[Window](),discs=[Target]()
        for i in plates.indices {
            let plate=plates[i]
            guard let layer=pieces.firstIndex(where:{ $0.name==plate.name }),
                  pieces[layer].paths.count==plate.ink.count,let lights=pieces[layer].lights else { continue }
            for (slot,light) in lights.enumerated() {
                guard plate.ink.indices.contains(light.path),light.field==nil else { continue }
                let a=light.alpha ?? 100,b=light.end ?? a
                var levels=[a]
                for stop in light.ramp ?? [] {
                    let linear=(a*(100-stop.at)+b*stop.at+50)/100
                    levels.append(stop.alpha ?? linear)
                }
                levels.append(b)
                if discs.count<8,let radial=light.radial,
                   let note=try Self.radialReadback(plate.ink[light.path],light:light,name:plate.name,alpha:levels) {
                    discs.append(.init(layer:layer,light:slot,values:levels,notes:note,radial:radial))
                }
                guard i>0,levels.contains(where:{ $0<85 }) else { continue }
                candidates.append(.init(layer:layer,light:slot,plate:i,row:light.path,alpha:levels))
            }
        }
        guard !candidates.isEmpty || !discs.isEmpty else { return [] }
        // Sample a bounded number of stations per mark. If a nearer
        // plane or the same layer already blocks the ray, it is not
        // an opportunity to change the covering stroke's opacity.
        for k in plates.indices where k+1<plates.count {
            let rear=plates[k]
            let possible=candidates.indices.filter { candidates[$0].plate>k }
            if possible.isEmpty { continue }
            for (slot,mark) in rear.ink.enumerated() {
                try Task.checkCancellation()
                let b=mark.bounds
                let left=max(0,b.minX),right=min(1920,b.maxX)
                let top=max(0,b.minY),bottom=min(1080,b.maxY)
                guard right-left>1,bottom-top>0.1 else { continue }
                let near=possible.filter { c in
                    let choice=candidates[c]
                    let r=plates[choice.plate].ink[choice.row].bounds
                    return r.maxX>left && r.minX<right && r.maxY>top && r.minY<bottom
                }
                guard !near.isEmpty else { continue }
                let w=min(22,max(3,Int((right-left)/60)))
                let h=min(14,max(3,Int((bottom-top)/62)))
                for y in 0..<h {
                    let v=top+(bottom-top)*(Double(y)+0.5)/Double(h)
                    for x in 0..<w {
                        let p=Vec2(left+(right-left)*(Double(x)+0.5)/Double(w),v)
                        guard mark.contains(p),!rear.holes.contains(where:{ $0.contains(p) }) else { continue }
                        var amount=mark.color(p).a*mark.opacity*rear.opacity
                        for j in rear.ink.indices where j>slot && amount>=0.12 && rear.ink[j].contains(p) {
                            amount*=1-rear.ink[j].color(p).a*rear.ink[j].opacity
                        }
                        guard amount>=0.12 else { continue }
                        for i in (k+1)..<plates.count {
                            if let hit=plates[i].hit(p) { amount*=1-hit.1.a*plates[i].opacity }
                            if amount<0.12 { break }
                        }
                        guard amount>=0.12 else { continue }
                        for c in near {
                            let dest=plates[candidates[c].plate],row=candidates[c].row
                            let field=dest.ink[row]
                            guard field.contains(p),field.color(p).a<0.85,
                                  !dest.holes.contains(where:{ $0.contains(p) }) else { continue }
                            // If this one mark were opaque, how much
                            // less of the rear contour could come through?
                            let here=dest.hit(p)?.1.a ?? 0
                            let through=1-here*dest.opacity
                            guard through>0,
                                  amount*(1-here)*dest.opacity/through>0.085 else { continue }
                            let name=rear.name+"#"+String(slot)
                            candidates[c].through[name,default:0]+=1
                            candidates[c].sampleCount+=1
                            candidates[c].lowX=min(candidates[c].lowX,Int(p.x))
                            candidates[c].lowY=min(candidates[c].lowY,Int(p.y))
                            candidates[c].highX=max(candidates[c].highX,Int(p.x))
                            candidates[c].highY=max(candidates[c].highY,Int(p.y))
                        }
                    }
                }
            }
        }
        var out=[Target]()
        for item in candidates.filter({ $0.sampleCount>=2 }).sorted(by:{
            if $0.sampleCount != $1.sampleCount { return $0.sampleCount>$1.sampleCount }
            return $0.layer==$1.layer ? $0.light<$1.light : $0.layer<$1.layer
        }).prefix(8) {
            let locations=[item.lowX,item.lowY,item.highX,item.highY]
            let rear=item.through.keys.sorted { a,b in
                let x=item.through[a] ?? 0,y=item.through[b] ?? 0
                return x==y ? a<b : x>y
            }.prefix(5)
            let title=plates[item.plate].name+"#"+String(item.row)
            let text="\(title) stop opacity \(item.alpha), rear marks \(rear.joined(separator:", ")), exposed near \(locations)"
            out.append(.init(layer:item.layer,light:item.light,values:item.alpha,notes:text))
        }
        #if ANIMUSE_GLM_LIVE
        print("Online transmission · \(out.count) front fills exposing rear marks · \(out.map(\.values))")
        print("Online radial boundaries · \(discs.count) · \(discs.filter { $0.values.allSatisfy { $0==100 } }.count) opaque at every stop")
        #endif
        for disc in discs {
            if let i=out.firstIndex(where:{ $0.layer==disc.layer && $0.light==disc.light }) {
                out[i] = .init(layer:disc.layer,light:disc.light,values:disc.values,
                               notes:out[i].notes+" · "+disc.notes,radial:disc.radial)
            } else { out.append(disc) }
        }
        return out
    }

    private struct ProductionPiece {
        let name:String
        let depth:Piece.Depth
        let foreground:Bool
        let opacity:Double
        let ink:[ProductionContour]
        let holes:[ProductionContour]

        // A translucent wash can reveal opaque stone within its own
        // layer. Composite inside the plate before applying layer opacity.
        func hit(_ p:Vec2,excluding skipped:Int?=nil) -> (Int,HexColor.RGBA)? {
            guard !holes.contains(where:{ $0.contains(p) }) else { return nil }
            var largest=0.0,slot=0
            var r=0.0,g=0.0,b=0.0,alpha=0.0
            for i in ink.indices.reversed() where i != skipped && ink[i].contains(p) {
                let c=ink[i].color(p)
                // A faint distant facet must reveal its own base wash
                // before this layer is composited over the sky.
                let weight=c.a*ink[i].opacity*(1-alpha)
                if weight>largest { slot=i; largest=weight }
                r+=c.r*weight; g+=c.g*weight; b+=c.b*weight; alpha+=weight
                if alpha>=1 { break }
            }
            guard alpha>0 else { return nil }
            return (slot,.init(r:r/alpha,g:g/alpha,b:b/alpha,a:alpha))
        }
    }

    /// Signed channel differences can be averaged over a preview pixel.
    /// Taking an absolute value before the resolve hides cancellation.
    private struct PaintDifference {
        var r=0.0,g=0.0,b=0.0
        var strength:Double { 255*max(abs(r),abs(g),abs(b)) }
        mutating func include(_ sample:Self) {
            r+=sample.r;g+=sample.g;b+=sample.b
        }
    }

    private static func paintDifference(_ point:Vec2,_ planes:[ProductionPiece],
                                        base:HexColor.RGBA,plane:Int,slot:Int) -> PaintDifference {
        func over(_ hit:(Int,HexColor.RGBA)?,_ weight:Double,_ below:HexColor.RGBA) -> HexColor.RGBA {
            guard let (_,colour)=hit else { return below }
            let a=weight*colour.a
            return .init(r:below.r+(colour.r-below.r)*a,
                         g:below.g+(colour.g-below.g)*a,
                         b:below.b+(colour.b-below.b)*a,a:1)
        }
        var shown=base,hidden=base
        for i in planes.indices {
            let layer=planes[i]
            let hit=layer.hit(point)
            shown=over(hit,layer.opacity,shown)
            if i<plane { hidden=shown }
            else {
                let alternate=i==plane ? layer.hit(point,excluding:slot) : hit
                hidden=over(alternate,layer.opacity,hidden)
            }
        }
        return PaintDifference(r:shown.r-hidden.r,g:shown.g-hidden.g,b:shown.b-hidden.b)
    }

    /// Estimate how much a transferred pencil path contributes in a
    /// 416-wide overview. Compare the same sample with and without that
    /// path, including same-layer paint and other depth planes. Use a
    /// bounded set of probes, never a second full-size render per pen.
    private func registeredLineReadback(_ plates:[ProductionPiece],base:HexColor.RGBA,
                                        source:[String:Int]) throws -> [String] {
        guard let paper=DirectorPencil.current,paper.board.subject == .setting else { return [] }
        let order=DirectorInkProof.fineProjection,step=1920.0/416.0
        let m=Double(order.count)
        var lookup=[Substring:Int]()
        for (id,stroke) in paper.strokes.enumerated() { lookup[stroke.paint.dropFirst(6)]=id }
        var quiet=[String](),reduced=[String](),examined=0
        var budget=112
        for (i,plate) in plates.enumerated() {
            guard let layer=source[plate.name],plate.ink.count==pieces[layer].paths.count else { continue }
            for (j,mark) in plate.ink.enumerated() {
                try Task.checkCancellation()
                guard budget>0,let id=lookup[pieces[layer].paths[j].dropFirst(6)] else { continue }
                let spine=paper.strokes[id].spine
                guard !spine.isEmpty else { continue }
                budget-=1
                var fine=[Double](),coarse=[Double]()
                func impact(_ q:Vec2) -> PaintDifference {
                    guard mark.contains(q) else { return PaintDifference() }
                    return Self.paintDifference(q,plates,base:base,plane:i,slot:j)
                }
                for k in 0..<5 {
                    let f=(Double(k)+0.5)*Double(spine.count)/5,t=f-floor(f)
                    let seg=spine[Int(f)]
                    let centre=t<1e-8 ? seg.from : seg.excerpt(0,t).to
                    guard (0.0..<1920).contains(centre.x),(0.0..<1080).contains(centre.y) else { continue }
                    let col=floor(centre.x/step),row=floor(centre.y/step)
                    var pixel=PaintDifference(),peak=impact(centre).strength
                    for (v,u) in order.enumerated() {
                        let x=col+(Double(u)+0.5)/m,y=row+(Double(v)+0.5)/m
                        let diff=impact(Vec2(x*step,y*step))
                        peak=max(peak,diff.strength)
                        pixel.include(diff)
                    }
                    fine.append(peak)
                    coarse.append(pixel.strength/m)
                }
                guard fine.count>=3 else { continue }
                examined+=1
                let a=fine.sorted()[fine.count/2],b=coarse.sorted()[coarse.count/2]
                #if ANIMUSE_GLM_LIVE
                guard zip(fine,coarse).allSatisfy({ $0.isFinite && $1>=0 && $1<=$0+1e-6 && $0<=255.001 }) else {
                    throw FilmRequestError.failed
                }
                #endif
                let row="\(layer)#\(j) \(Int(a.rounded()))→\(Int(b.rounded()))"
                if a>=16,b<8 { reduced.append(row) }
                if a<12 { quiet.append(row) }
            }
        }
        guard examined>0 else { return [] }
        #if ANIMUSE_GLM_LIVE
        print("Online pencil contribution · \(examined) mapped · \(quiet.count) weak before reduction · \(reduced.count) weak only at 416")
        #endif
        guard !quiet.isEmpty || !reduced.isEmpty else { return [] }
        var report="Transferred lines at rest. Layer#path and median estimated colour effect with vs without the stroke, 0…255, strongest local sample → 416-wide pixel. "
        if !quiet.isEmpty { report+="Covered or low contrast even locally: "+quiet.prefix(10).joined(separator:", ")+". " }
        if !reduced.isEmpty { report+="Lost mainly to reduction: "+reduced.prefix(10).joined(separator:", ")+". " }
        return [report+"Judge at the chosen shot scale. Preserve deliberate atmosphere and occlusion. Edit weight or value on the original line when needed instead of stacking duplicates."]
    }

    /// Compare the composite at interior samples with and without one of
    /// the new strokes. Visibility is measured through foreground shapes,
    /// the cutout masks, group opacity and per-stop alpha. This is a vector
    /// readback at rest. It does not rate the artist or require any subject.
    func inspectFinish(_ edition:DirectorFinish.Edition,issued:DirectorFinish) throws -> DirectorFinish.Exposure? {
        guard edition.canvas.ink == .scenery,pieces.allSatisfy({ $0.depth != nil }) else { return nil }
        let planes=try productionPlates(layers())
        let base=HexColor.parse(background)
        func difference(_ point:Vec2,_ plane:Int,_ slot:Int) -> Double {
            Self.paintDifference(point,planes,base:base,plane:plane,slot:slot).strength
        }
        func impact(_ contour:ProductionContour,_ plane:Int,_ slot:Int) -> Double {
            let rect=contour.bounds
            let top=max(0,rect.minY),bottom=min(1080,rect.maxY)
            guard bottom>top,rect.maxX>0,rect.minX<1920 else { return 0 }
            var peak=0.0
            // Pick real painted chords, including tapered splines where
            // the centre of the bounding box may be empty. Limit probes.
            for ratio in [0.5,0.25,0.75,0.125,0.875] {
                let y=top+(bottom-top)*ratio
                var crossings=[Double]()
                for line in contour.lines {
                    for (a,b) in zip(line,line.dropFirst()) where (a.y>y) != (b.y>y) {
                        crossings.append(a.x+(b.x-a.x)*((y-a.y)/(b.y-a.y)))
                    }
                }
                crossings.sort()
                var width=0.0,at=0.0
                for (left,right) in zip(crossings,crossings.dropFirst()) {
                    let x=max(0,left),dx=min(1920,right)-x
                    guard dx>width,contour.contains(Vec2(x+dx*0.5,y)) else { continue }
                    width=dx
                    at=x
                }
                guard width>0 else { continue }
                let middle=Vec2(at+width*0.5,y)
                peak=max(peak,difference(middle,plane,slot))
                if peak>=24 { break }
            }
            return peak
        }
        guard issued.runs.count==edition.ranges.count else { throw DirectorInk.required }
        var report=DirectorFinish.Exposure()
        var evidence=[DirectorFinish.Exposure.Sample]()
        var gridBudget=860
        func area(_ contour:ProductionContour,_ plane:Int,_ slot:Int) throws -> Int {
            let b=contour.bounds
            let x=max(0,b.minX),y=max(0,b.minY)
            let w=min(1920,b.maxX)-x,h=min(1080,b.maxY)-y
            guard w>0,h>0,w*h>=124_416,gridBudget>0 else { return 0 }
            var inside=0,visible=0
            for row in 0..<6 {
                try Task.checkCancellation()
                for col in 0..<12 {
                    let q=Vec2(x+w*(0.5+Double(col))/12,y+h*(0.5+Double(row))/6)
                    guard contour.contains(q) else { continue }
                    inside+=1
                    if difference(q,plane,slot)>=10 { visible+=1 }
                }
            }
            gridBudget-=72
            guard inside>=60 else { return 0 }
            return Int((100*w*h*Double(visible)/(72*1920*1080)).rounded())
        }
        for (i,layer) in planes.enumerated() {
            guard let rows=edition.additions[layer.name],!rows.isEmpty,
                  let plate=edition.canvas.layers.first(where:{ $0.name==layer.name }) else { continue }
            guard plate.before==plate.paths.count,layer.ink.count==plate.before+rows.count else { throw DirectorInk.required }
            for j in plate.before..<layer.ink.count {
                try Task.checkCancellation()
                let d=impact(layer.ink[j],i,j)
                guard let owner=edition.ranges.indices.first(where:{
                    issued.runs[$0].on==layer.name && edition.ranges[$0].contains(j)
                }) else { throw DirectorInk.required }
                let broad=try area(layer.ink[j],i,j)
                evidence.append(.init(run:owner,at:j-edition.ranges[owner].lowerBound,peak:d,area:broad))
                report.total+=1
                if d>=10 { report.visible+=1 }
                if d>=24 { report.strong+=1 }
            }
        }
        try report.inspect(evidence,issued:issued,canvas:edition.canvas)
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            print("Online contrast readback · \(report.total) strokes · \(report.visible) visible · \(report.strong) pronounced")
        }
        #endif
        return report
    }

    /// Test the ink the model has actually marked for magnification or
    /// fixation. A valid index and an in-bounds rectangle do not mean that
    /// the plate is visible through the layers over it. Pose moving paths
    /// on the same shot-relative timeline used by the editor.
    private func checkPaintedFocus(_ local:[DirectorBoard.Shot]) throws {
        let shots=local.count
        let slots=local.indices.filter { local[$0].lens==DirectorBoard.DetailLens.fixture.rawValue }.map { $0+1 }
        let actors=local.map { $0.moves.count }
        var selected=[Int:[Detail]]()
        for piece in pieces {
            for row in (piece.inserts ?? [])+(piece.gaze ?? []) {
                guard (3...4).contains(row.count) else { throw DirectorInk.required }
                let start=row[row.count-2],length=row[row.count-1]
                guard (1...shots).contains(row[0]),piece.paths.indices.contains(start),
                      length>0,length<=piece.paths.count-start else { throw DirectorInk.required }
                let target=Detail(piece:piece.name,paths:start..<(start+length))
                if !(selected[row[0]] ?? []).contains(where:{ $0.piece==target.piece && $0.paths==target.paths }) {
                    selected[row[0],default:[]].append(target)
                }
            }
        }
        guard !selected.isEmpty else { return }
        var layers=try self.layers()
        let clock=FrameClock(nominal:24)
        let cuts=(0..<shots).map { ($0*101)..<($0*101+101) }
        try animateInk(in:&layers,shots:cuts,clock:clock)
        let base=try productionPlates(layers,requireDepth:false)
        var moving=[Int:Layer]()
        for (i,plane) in base.enumerated() {
            if let layer=layers.first(where:{ $0.name==plane.name && $0.hasPointKeys }) { moving[i]=layer }
        }
        for number in selected.keys.sorted() {
            try Task.checkCancellation()
            guard var pending=selected[number] else { continue }
            var report=DirectionFailure("镜头主体没有可辨识的笔画。")
            let moments=moving.isEmpty ? [50] : [50,25,75,0,100]
            for moment in moments where !pending.isEmpty {
                let t=clock.seconds(cuts[number-1].lowerBound+moment)
                var plates=base
                for (i,source) in moving {
                    guard let frame=source.vectorArt(at:t) else { throw DirectorInk.required }
                    let old=base[i]
                    plates[i]=ProductionPiece(name:old.name,depth:old.depth,foreground:old.foreground,
                        opacity:old.opacity,ink:frame.shapes.map(ProductionContour.init),holes:old.holes)
                }
                var unseen=[Detail]()
                for detail in pending {
                    guard let i=plates.firstIndex(where:{ $0.name==detail.piece }),
                          let original=pieces.firstIndex(where:{ $0.name==detail.piece }),
                          detail.paths.upperBound<=plates[i].ink.count else { throw DirectorInk.required }
                    let read=Self.readFocus(detail.paths,in:i,plates:plates)
                    if read.visible { continue }
                    unseen.append(detail)
                    let message="本场第 \(number) 镜指定的主体图层 \(original) 笔画 \(detail.paths.lowerBound)…\(detail.paths.upperBound-1) 在叠层后被遮挡（下标从 0 数）。"
                    if let j=read.obstruction,let above=pieces.firstIndex(where:{ $0.name==plates[j].name }) {
                        let adjust=j>i && pieces[original].depth==pieces[above].depth &&
                            (pieces[original].foreground==true)==(pieces[above].foreground==true)
                        if let row=read.stroke,pieces[above].paths.indices.contains(row) {
                            let note="在 \(moment)% 仅露出 \(read.exposed)/\(read.samples) 个样本。遮挡来自图层 \(above) 第 \(row) 笔。下标均从零起算。"
                            report=DirectionFailure(message+note,
                                redraw:.reveal(above,row,original,detail.paths,slots,actors))
                        } else {
                            report=DirectionFailure(message+" 遮挡来自图层 \(above)。请保持构图与主体，调整遮挡关系。",
                                                    redraw:adjust ? .stacking : .targets(slots,actors))
                        }
                    } else {
                        report=DirectionFailure(message+" 请检查遮片、透明度和运动位置。",redraw:.targets(slots,actors))
                    }
                }
                pending=unseen
            }
            if !pending.isEmpty { throw report }
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled { print("Online painted focus · shot \(number) · \(selected[number]?.count ?? 0) targets through composite") }
            #endif
        }
    }

    /// Compute selected paint contribution, including internal overdraw,
    /// holes, gradients and group opacity. Probe both broad and narrow ink.
    private struct Occlusion {
        let visible:Bool
        let obstruction:Int?
        let stroke:Int?
        let samples,exposed:Int
        let covered:Rect?
    }

    private static func readFocus(_ paths:Range<Int>,in index:Int,plates:[ProductionPiece],coarse:Bool=false,
                                  ignoreSiblings:Range<Int>?=nil) -> Occlusion {
        let plane=plates[index]
        var minX=Double.infinity,minY=Double.infinity,maxX = -Double.infinity,maxY = -Double.infinity
        for contour in plane.ink[paths] {
            let b=contour.bounds
            minX=min(minX,b.minX); minY=min(minY,b.minY); maxX=max(maxX,b.maxX); maxY=max(maxY,b.maxY)
        }
        var blocked=[Int:Int](),sampled=0,visible=0
        var blocks=[Int:[Int:Int]]()
        var cover=[Vec2]()
        func hit(_ i:Int,_ stroke:Int,_ p:Vec2) {
            blocked[i,default:0]+=1
            blocks[i,default:[:]][stroke,default:0]+=1
            cover.append(p)
        }
        func probe(_ p:Vec2) {
            guard p.x>=0,p.x<=1920,p.y>=0,p.y<=1080,
                  plane.ink[paths].contains(where:{ $0.contains(p) }) else { return }
            sampled+=1
            guard !plane.holes.contains(where:{ $0.contains(p) }) else { cover.append(p);return }
            var remain=1.0,contribution=0.0
            var internalCover = -1
            for j in plane.ink.indices.reversed() where j>=paths.lowerBound && plane.ink[j].contains(p) {
                if ignoreSiblings?.contains(j)==true,!paths.contains(j) { continue }
                let a=plane.ink[j].color(p).a*plane.ink[j].opacity
                if paths.contains(j) { contribution+=a*remain }
                else if a>0.05,internalCover<0 { internalCover=j }
                remain*=1-a
                if remain<0.001 { break }
            }
            contribution*=plane.opacity
            if contribution<0.06 { hit(index,internalCover,p);return }
            for j in plates.indices where j>index {
                guard let paint=plates[j].hit(p) else { continue }
                contribution*=1-paint.1.a*plates[j].opacity
                if contribution<0.06 { hit(j,paint.0,p);return }
            }
            visible+=1
        }
        let count=coarse ? 7 : 15
        for y in 0..<count {
            for x in 0..<count {
                probe(Vec2(minX+(Double(x)+0.5)*(maxX-minX)/Double(count),
                           minY+(Double(y)+0.5)*(maxY-minY)/Double(count)))
            }
        }
        if !coarse,sampled<12 {
            for path in plane.ink[paths].prefix(24) {
                let b=path.bounds
                for step in 1...9 {
                    let y=b.minY+b.height*Double(step)/10
                    var crossings=[Double]()
                    for line in path.lines {
                        for (a,c) in zip(line,line.dropFirst()) where (a.y>y) != (c.y>y) {
                            crossings.append(a.x+(c.x-a.x)*(y-a.y)/(c.y-a.y))
                        }
                    }
                    crossings.sort()
                    for (a,c) in zip(crossings,crossings.dropFirst()).prefix(8) { probe(Vec2((a+c)/2,y)) }
                }
            }
        }
        let obstruction=plates.indices.max { (blocked[$0] ?? 0)<(blocked[$1] ?? 0) }
        let seen=visible>0 && visible*6>=sampled
        let blocker=blocked.isEmpty ? nil : obstruction
        let stroke=blocker.flatMap { i in
            blocks[i]?.keys.sorted().max { a,b in (blocks[i]?[a] ?? 0)<(blocks[i]?[b] ?? 0) }
        }
        return .init(visible:seen,obstruction:blocker,stroke:stroke,samples:sampled,exposed:visible,
                     covered:cover.isEmpty ? nil : Rect.bounding(points:cover))
    }

    /// Trace a hypothetical opaque mark at the top of the selected run,
    /// including places where the artist has not yet put down any paint.
    /// The order and the threshold are the same as readFocus(ignoreSiblings:).
    /// We never change depth, place a mark or fill a hole from this survey.
    private static func openForInk(_ p:Vec2,above slots:Range<Int>,in index:Int,plates:[ProductionPiece]) -> Bool {
        let plane=plates[index]
        guard p.x>=0,p.x<=1920,p.y>=0,p.y<=1080,!plane.holes.contains(where:{ $0.contains(p) }) else { return false }
        var light=plane.opacity
        for i in plane.ink.indices.reversed() {
            if i<slots.upperBound { break }
            let contour=plane.ink[i]
            if contour.contains(p) {
                light*=1-contour.color(p).a*contour.opacity
                if light<0.06 { return false }
            }
        }
        for i in plates.indices where i>index {
            if let (_,paint)=plates[i].hit(p) {
                light*=1-paint.a*plates[i].opacity
                if light<0.06 { return false }
            }
        }
        return light>=0.06
    }

    /// Local coordinates, not grid indices. Compress rows into pairs of
    /// inclusive sample positions. Thin horizontal subjects need samples
    /// within their own height, even when they miss the coarse light grid.
    private static func openRows(_ w:DirectorInsertDrawing.Window,positions:[Int],slots:Range<Int>,
                                 plane:Int,plates:[ProductionPiece]) throws -> [[Int]] {
        var result=[[Int]]()
        for y in positions {
            try Task.checkCancellation()
            var row=[y],inside=false
            for x in stride(from:0,through:1024,by:16) {
                let p=Vec2(w.toStage.dx+Double(x)*w.toStage.scale,w.toStage.dy+Double(y)*w.toStage.scale)
                let free=openForInk(p,above:slots,in:plane,plates:plates)
                if free != inside {
                    row.append(free ? x : x-16)
                    inside=free
                }
            }
            if inside { row.append(1024) }
            result.append(row)
        }
        return result
    }

    struct InsertSurvey {
        var visible=[Int:[String]]()
        var openings=[Int:[[Int]]]()
    }

    /// Return the signal that actually reaches the camera from the model's
    /// selected contours. The rest of the painting supplies occlusion and
    /// colour context only. No object class, drawing or geometry is inferred.
    func focusSamples(_ windows:[DirectorInsertDrawing.Window]) throws -> InsertSurvey {
        let plates=try productionPlates(layers(),requireDepth:false)
        let base=HexColor.parse(background)
        let back=base.r*0.21+base.g*0.72+base.b*0.07
        func priority(_ w:DirectorInsertDrawing.Window) -> Int {
            !w.shots.isEmpty ? 0 : (!w.sight.isEmpty ? 1 : 2)
        }
        let ordered=windows.sorted { (priority($0),$0.id)<(priority($1),$1.id) }
        var result=InsertSurvey()
        for (rank,w) in ordered.prefix(12).enumerated() {
            guard pieces.indices.contains(w.layer),
                  let index=plates.firstIndex(where:{ $0.name==pieces[w.layer].name }) else { continue }
            let selected=plates[index]
            guard w.slots.lowerBound>=0,w.slots.upperBound<=selected.ink.count else { continue }
            let radius=min(496,max(8,Int((w.extent.height*w.toLocal.scale*0.61).rounded())))
            let ys=(-5...5).map { 512+$0*radius/5 }
            let openings=try Self.openRows(w,positions:ys,slots:w.slots,plane:index,plates:plates)
            if openings.contains(where:{ $0.count != 3 || $0[1] != 0 || $0[2] != 1024 }) {
                result.openings[w.id]=openings
            }
            guard rank<6 else { continue }
            func sample(_ p:Vec2) -> Character {
                guard selected.ink[w.slots].contains(where:{ $0.contains(p) }) else {
                    return Self.openForInk(p,above:w.slots,in:index,plates:plates) ? "." : "#"
                }
                var light=back,amount=0.0
                for (i,plate) in plates.enumerated() {
                    guard let (_,paint)=plate.hit(p) else { continue }
                    let alpha=paint.a*plate.opacity
                    light=light*(1-alpha)+(paint.r*0.21+paint.g*0.72+paint.b*0.07)*alpha
                    if i==index {
                        var free=1.0
                        for j in stride(from:plate.ink.count-1,through:w.slots.lowerBound,by:-1) {
                            let mark=plate.ink[j]
                            guard free>0.001,mark.contains(p) else { continue }
                            let share=mark.opacity*mark.color(p).a*free
                            if w.slots.contains(j) { amount+=share*plate.opacity }
                            free-=share
                        }
                    } else if i>index { amount*=1-alpha }
                }
                if amount<0.15 { return "x" }
                return Character(String(max(0,min(9,Int(10*light)))))
            }
            var map=[String]()
            let scale=w.toStage.scale*1024/18
            for row in 0..<18 {
                try Task.checkCancellation()
                var line=""
                for column in 0..<18 {
                    line.append(sample(Vec2(w.toStage.dx+(Double(column)+0.5)*scale,
                                            w.toStage.dy+(Double(row)+0.5)*scale)))
                }
                map.append(line)
            }
            result.visible[w.id]=map
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            var blocked=0
            for grid in result.visible.values {
                for row in grid { blocked+=row.filter { $0=="#" }.count }
            }
            print("Online local readback · \(result.visible.count) scanned · \(windows.count) windows · \(windows.filter { !$0.sight.isEmpty }.count) gaze")
            print("Online empty paper · \(blocked) covered blank samples · \(result.openings.count) windows with interrupted exposure")
        }
        #endif
        return result
    }

    /// Compare the final composite on the two sides of each visible
    /// contour. A continuous material can disappear against a neighbouring
    /// colour, even with perfect attachment to its moving part. Report
    /// evidence at the source coordinates. Only the artist can decide
    /// whether losing an edge is intentional.
    private struct BoundarySample {
        let plate,stroke:Int
        let rgb:Vec2
        let blue:Double
        func difference(_ other:Self) -> Double {
            max(abs(rgb.x-other.rgb.x),abs(rgb.y-other.rgb.y),abs(blue-other.blue))*255
        }
    }

    private static func boundaryNotes(_ plates:[ProductionPiece],base:HexColor.RGBA,
                                      candidates:[(plane:Int,row:Int,source:Int)]) throws -> [String] {
        func sample(_ p:Vec2) -> BoundarySample {
            var r=0.0,g=0.0,b=0.0,remain=1.0,peak=0.0
            var layer = -1,path = -1
            for i in plates.indices.reversed() {
                guard let (j,c)=plates[i].hit(p) else { continue }
                let weight=remain*plates[i].opacity*c.a
                if weight>peak { peak=weight;layer=i;path=j }
                r+=weight*c.r;g+=weight*c.g;b+=weight*c.b
                remain-=weight
                if remain<=0.0001 { break }
            }
            if remain>peak { layer = -1;path = -1 }
            return .init(plate:layer,stroke:path,rgb:Vec2(r+remain*base.r,g+remain*base.g),blue:b+remain*base.b)
        }
        struct Finding {
            let fraction:Double
            let length:Double
            let label:String
        }
        var notes=[Finding](),samples=0
        var contacts=[(length:Double,plane:Int,stroke:Int,source:Int,a:Vec2,b:Vec2)]()
        for (i,j,source) in candidates.prefix(96) {
            try Task.checkCancellation()
            let mark=plates[i].ink[j]
            var length=0.0
            var edges=[(a:Vec2,b:Vec2,until:Double)]()
            for line in mark.lines where line.count>=3 {
                guard var previous=line.last else { continue }
                for p in line {
                    let size=p.distance(to:previous)
                    if size>0.001 {
                        length+=size
                        edges.append((previous,p,length))
                    }
                    previous=p
                }
            }
            guard length>=12,length.isFinite else { continue }
            // Examine a dominant shallow edge near the underside of
            // each actual shape. An edge facing the canvas can belong
            // to a suspended form as well as a missing connection.
            let bottom=mark.bounds.maxY
            var best=36.0,chosen:(Vec2,Vec2)?
            for segment in edges {
                let a=segment.a,b=segment.b,span=abs(b.x-a.x)
                if span>best,abs(b.y-a.y)<0.30*span,
                   min(a.y,b.y)>=bottom-max(6,0.22*mark.bounds.height) {
                    best=span
                    chosen=(a,b)
                }
            }
            if let (a,b)=chosen { contacts.append((best,i,j,source,a,b)) }
            var n=0,outer=0,edge=0
            var weakest=Double.infinity,near=Vec2.zero
            var low=[Vec2]()
            for k in 0..<20 {
                let s=length*(Double(k)+0.5)/20
                while edge<edges.count && edges[edge].until<s { edge+=1 }
                guard edge<edges.count else { break }
                let (a,b,end)=edges[edge]
                let delta=b-a,span=a.distance(to:b)
                let m=b-delta*((end-s)/span)
                guard m.x>=1,m.x<=1919,m.y>=1,m.y<=1079 else { continue }
                let offset=Vec2(-delta.y,delta.x)*(0.75/span)
                let x=sample(m-offset),y=sample(m+offset)
                let left=x.plate==i && x.stroke==j,right=y.plate==i && y.stroke==j
                guard left != right else { continue }
                n+=1;samples+=1
                let difference=x.difference(y)
                guard difference<18 else { continue }
                low.append(m)
                if x.plate != y.plate { outer+=1 }
                if difference<weakest { weakest=difference;near=m }
            }
            guard n>=3,low.count>=2,outer>0 || low.count*2>=n else { continue }
            let fraction=Double(low.count)/Double(n)
            let label="layer \(source) path \(j) · \(low.count)/\(n) weak, \(outer) between planes, min \(Int(weakest.rounded())) near [\(Int(near.x.rounded())),\(Int(near.y.rounded()))]"
            notes.append(.init(fraction:fraction,length:length,label:label))
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            print("Online edge readback · \(samples) visible boundary pairs · \(min(12,notes.count)) weak edge notes")
        }
        #endif
        var intervals=[String]()
        let order=contacts.sorted {
            if $0.length != $1.length { return $0.length>$1.length }
            return $0.plane==$1.plane ? $0.stroke<$1.stroke : $0.plane<$1.plane
        }
        let names=Dictionary(candidates.map { ($0.plane,$0.source) },uniquingKeysWith:{ a,_ in a })
        func label(_ value:BoundarySample) -> String {
            guard let layer=names[value.plate] else { return "base" }
            return "\(layer)#\(value.stroke)"
        }
        for c in order.prefix(36) where intervals.count<8 {
            try Task.checkCancellation()
            var distances=[String]()
            for fraction in [0.25,0.50,0.75] {
                let p=c.a.lerp(c.b,fraction)
                guard p.x>0,p.x<1920,p.y>0,p.y<1074 else { continue }
                let top=sample(p-Vec2(0,1)),support=sample(p+Vec2(0,1))
                guard top.plate==c.plane,top.stroke==c.stroke,
                      support.plate != c.plane || support.stroke != c.stroke else { continue }
                for d in stride(from:3,through:144,by:3) {
                    guard p.y+Double(d)<1080 else { break }
                    let lower=sample(p+Vec2(0,Double(d)))
                    if lower.plate != support.plate || lower.stroke != support.stroke {
                        if d>=9 {
                            distances.append("[\(Int(p.x.rounded())),\(Int(p.y.rounded()))] \(label(support)) \(d)→\(label(lower))")
                        }
                        break
                    }
                }
            }
            if distances.count>=2 {
                intervals.append("\(c.source)#\(c.stroke) "+distances.joined(separator:", "))
            }
        }
        #if ANIMUSE_GLM_LIVE
        print("Online lower edges · \(contacts.count) candidates · \(intervals.count) visible intervals")
        #endif
        var result=[String]()
        if !intervals.isEmpty {
            result.append("Layer#path lower edge samples. [x,y] underlying layer#path, then pixels down to the next visible layer#path. Check the actual picture. Which solids touch a supporting plane, overlap it or cast a shadow across it? Correct gaps and tangencies that contradict your design. Preserve actual suspension, open air, perspective and intentional omissions.")
            result+=intervals
        }
        guard !notes.isEmpty else { return result }
        let ranked=notes.sorted {
            if $0.fraction != $1.fraction { return $0.fraction>$1.fraction }
            if $0.length != $1.length { return $0.length>$1.length }
            return $0.label<$1.label
        }
        return result+["Boundary samples on your visible, photographed or moving layers. Weak means the largest RGB change was under 18/255 across the painted edge. Minimum value and point use canvas coordinates. Keep intended lost edges. Check whether important forms or connections accidentally vanish. The decision and any edit are yours."]+ranked.prefix(12).map(\.label)
    }

    /// Inspect visible paint relative to the author's *earlier* supporting
    /// surfaces. Including the stroke being inspected in its own mask hides
    /// exactly the overhang we need to report. No palette, face diagram or
    /// expected feature coordinates are used.
    private static func planeEdges(_ marks:[ProductionContour],labels:[String],face:Rect,
                                   planes:Set<Int>,fit:DirectorInk.Registration,
                                   owner:(Vec2)->Int?,point:(Vec2)->String) throws -> (rows:[String],check:[String]) {
        var notes=[String](),check=[String]()
        let ordered=planes.sorted(),span=face.width*face.height
        guard span>0 else { return ([],[]) }
        for i in marks.indices where labels[i].hasPrefix("paths#") || labels[i].hasPrefix("foreground#") {
            try Task.checkCancellation()
            let item=marks[i],flat=marks[i].lines.flatMap { $0 }
            let b=Rect.bounding(points:flat)
            guard b.width>=face.width*0.12,b.height>=face.height*0.085,
                  b.width*b.height>=0.019*span else { continue }
            let oval=flat.count>=10 && flat.allSatisfy { p in
                let d=hypot(2*(p.x-b.center.x)/b.width,2*(p.y-b.center.y)/b.height)
                return (0.94...1.06).contains(d)
            }
            let support=ordered.filter { $0<i && marks[$0].opacity>0 }
            guard !support.isEmpty || (planes.contains(i) && oval) else { continue }
            var seen=0,inside=0,exposed=[Vec2]()
            var areas=[Int:Int]()
            for y in 0..<24 {
                for x in 0..<24 {
                    let p=Vec2(b.minX+b.width*(Double(x)+0.5)/24,b.minY+b.height*(Double(y)+0.5)/24)
                    guard item.contains(p),owner(p)==i else { continue }
                    seen+=1
                    if let j=support.reversed().first(where:{ marks[$0].contains(p) }) {
                        inside+=1
                        areas[j,default:0]+=1
                    } else { exposed.append(p) }
                }
            }
            // A new plane can legitimately define the silhouette. Ask for
            // a decision only on a broad geometric oval or on a significant
            // visible protrusion from a mostly supported patch.
            guard seen>=36 else { continue }
            let mass=Double(seen)*b.width*b.height/(576*span)
            let broad=oval && mass>=0.027 && (planes.contains(i) || inside*4>=seen*3)
            let patch=mass>=0.012 && inside*3>=seen*2 && exposed.count>=3 &&
                (planes.contains(i) || oval || (inside*5>=seen*4 && item.end != nil))
            guard broad || patch else { continue }
            var line=labels[i]+(oval ? " near-elliptical" : " colour plane")
            if !support.isEmpty {
                let chart=support.compactMap { k in areas[k].map { labels[k]+" \($0)" } }
                line+=". \(inside)/\(seen) visible samples land on earlier declared planes ("+chart.joined(separator:", ")+")."
            }
            if patch {
                // Sample the exposed side only. Show the artist an actual
                // outside point and its nearest point on the supporting ink.
                var depth=0.0,location=Vec2.zero,edge=Vec2.zero
                for j in stride(from:0,to:exposed.count,by:max(1,exposed.count/48)) {
                    let p=exposed[j]
                    var distance=Double.infinity,nearest=p
                    for k in support {
                        for path in marks[k].lines {
                            guard var a=path.last else { continue }
                            for b in path {
                                defer { a=b }
                                let v=b-a
                                guard v.dot(v)>1e-12 else { continue }
                                let u=max(0,min(1,(p-a).dot(v)/v.dot(v)))
                                let q=a+v*u,d=q.distance(to:p)
                                if d<distance { nearest=q;distance=d }
                            }
                        }
                    }
                    if distance.isFinite,distance>depth { depth=distance;location=p;edge=nearest }
                }
                let reach=depth*fit.scale
                guard broad || (reach.isFinite && reach>=3.0) else { continue }
                if reach.isFinite,reach>0,reach<1_000_000 {
                    line+=" Outside at "+point(location)+", nearest supporting edge "+point(edge)+", measured gap \(Int(reach.rounded())) local units."
                }
            }
            if oval { line+=" Check the exposed arc and turn of the surface, including its tangent at the join." }
            notes.append(line)
            check.append(labels[i])
            if check.count>=6 { break }
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            print("Online plane support · \(planes.count) declared · \(check.count) to review · \(check.joined(separator:","))")
        }
        #endif
        if !notes.isEmpty {
            notes.insert("Visible geometric planes. Earlier support excludes the inspected stroke itself. Judge whether a shape should define the outer contour or stay within it. A light, blush or cast shadow belonging to a surface should follow its turn. Keep real overhangs. A round construction contour may need a more articulated silhouette in this pose.",at:0)
        }
        return (notes,check)
    }

    /// Inspect the *submitted* contour and the visible stack. Return
    /// addresses and coordinates to the artist. These signals never
    /// delete paint or guess what a prop, hair lock or scar should be.
    private static func surfaceCrossings(_ art:VectorArt,marks:[ProductionContour],labels:[String],drawing:DirectorDetail,
                                         fit:DirectorInk.Registration) throws -> (rows:[String],check:[String]) {
        let planes=Set(drawing.faceSurface ?? []).filter { marks.indices.contains($0) }
        let face=Rect.bounding(points:planes.flatMap { marks[$0].lines.flatMap { $0 } })
        guard !planes.isEmpty,!face.isEmpty,face.width>0,face.height>0 else { return ([],[]) }
        var notes=[String](),check=[String]()
        let top=Array(marks.indices.reversed().filter { marks[$0].opacity>0 })
        func owner(_ p:Vec2) -> Int? { top.first { marks[$0].contains(p) } }
        func point(_ p:Vec2) -> String {
            let u=p.x*fit.scale+fit.dx,v=p.y*fit.scale+fit.dy
            guard abs(u)<1_000_000,abs(v)<1_000_000 else { return "?" }
            return "[\(Int(u.rounded())),\(Int(v.rounded()))]"
        }
        func flag(_ name:String) {
            if !check.contains(name),check.count<12 { check.append(name) }
        }

        // R follows the entire source outline even when later fills
        // have hidden part of it. Measure the original arc-length
        // parameter in the painter's local coordinates.
        let original=try DirectorInk.character.layer(drawing.paths,magnification:fit.scale)
        var positions=[String]()
        let selected=planes.filter(original.indices.contains).sorted { a,b in
            let x=DirectorInk.paintBox([art.shapes[a]]),y=DirectorInk.paintBox([art.shapes[b]])
            return x.width*x.height==y.width*y.height ? a<b : x.width*x.height>y.width*y.height
        }
        for i in selected.prefix(6) {
            try Task.checkCancellation()
            guard let source=DirectorPart("",0,0,original[i]).art.shapes.first else { continue }
            let chart=DirectorInk.arcPositions(source,scale:1.5) { a,b in
                let p=(a-Vec2(fit.dx,fit.dy))*(1/fit.scale)
                let q=(b-Vec2(fit.dx,fit.dy))*(1/fit.scale)
                return owner(p)==i || owner(q)==i
            }
            if let chart { positions.append(labels[i]+" "+chart) }
        }
        for (slot,raw) in drawing.paths.enumerated() {
            try Task.checkCancellation()
            let text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
            let words=(text.hasPrefix("#") ? text.dropFirst() : text[...]).split(whereSeparator:{ $0.isWhitespace || $0=="," })
            guard words.count>=5,words[1]=="R",let id=Int(words[2]),id>=0,id<slot,
                  let first=Double(words[3]),let last=Double(words[4]),first<last,
                  let outline=DirectorPart("",0,0,original[id]).art.shapes.first,
                  let loop=try? DirectorInk.measuredLoop(outline) else { continue }
            var j=1,blocked=[(Int,Int,Int)]()
            for tick in 0..<200 {
                let s=loop.length*(Double(tick)+0.5)/200
                while j<loop.line.count-1,loop.distance[j]<s { j+=1 }
                let u=loop.line[j-1],v=loop.line[j]
                let d=loop.distance[j]-loop.distance[j-1]
                guard d>0 else { continue }
                let q=u.lerp(v,(s-loop.distance[j-1])/d)
                let p=Vec2((q.x-fit.dx)/fit.scale,(q.y-fit.dy)/fit.scale)
                let off=Vec2(u.y-v.y,v.x-u.x)*(1.5/(fit.scale*d))
                // A later fill must bury *both* banks of the trace.
                guard let barrier=top.first(where:{ $0<slot && $0>id && marks[$0].contains(p-off) && marks[$0].contains(p+off) }) else { continue }
                if let current=blocked.last,current.2==barrier,current.1==tick {
                    blocked[blocked.count-1].1=tick+1
                } else { blocked.append((tick,tick+1,barrier)) }
            }
            let buried=blocked.filter { $0.1-$0.0>=4 && Double($0.0)<last*2 && Double($0.1)>first*2 }
            if buried.isEmpty { continue }
            let chart=buried.prefix(7).map { "\(Double($0.0)/2)…\(Double($0.1)/2)% under "+labels[$0.2] }
            notes.append(labels[slot]+" traces "+labels[id]+" \(first)…\(last)%. Source edge already covered at "+chart.joined(separator:", ")+".")
            if buried.contains(where:{ planes.contains($0.2) && min(last*2,Double($0.1))-max(first*2,Double($0.0))>=6 }) {
                flag(labels[slot])
            }
        }

        // Widths often fall between successive brightness-grid centres.
        // Intersect each rendered edge with vertical scanlines, then ask
        // which filled planes are actually visible on either side.
        var transverse=0
        for i in marks.indices where !planes.contains(i) {
            guard labels[i].hasPrefix("paths#") || labels[i].hasPrefix("foreground#"),
                  marks[i].bounds.width>=face.width*0.24 else { continue }
            try Task.checkCancellation()
            var band=[Vec2](),longest=[Vec2]()
            for tick in 0..<64 {
                let x=face.minX+face.width*(Double(tick)+0.5)/64
                var cuts=[Double]()
                for line in marks[i].lines {
                    for (a,b) in zip(line,line.dropFirst()) where (a.x<=x && b.x>x) || (b.x<=x && a.x>x) {
                        cuts.append(a.y+(b.y-a.y)*(x-a.x)/(b.x-a.x))
                    }
                }
                cuts.sort()
                var match:Vec2?
                for (lo,hi) in zip(cuts,cuts.dropFirst()) where hi-lo<face.height*0.056 && hi-lo>0.0001 {
                    let p=Vec2(x,(lo+hi)*0.5),pad=0.85/fit.scale
                    if let tail=band.last,abs(p.y-tail.y)>face.height*0.08 { continue }
                    guard owner(p)==i,let left=owner(Vec2(x,lo-pad)),let right=owner(Vec2(x,hi+pad)),
                          planes.contains(left),planes.contains(right) else { continue }
                    let c=marks[i].color(p),a=marks[left].color(Vec2(x,lo-pad)),b=marks[right].color(Vec2(x,hi+pad))
                    func contrast(_ v:HexColor.RGBA) -> Double {
                        abs(0.2126*(v.r-c.r)+0.7152*(v.g-c.g)+0.0722*(v.b-c.b))
                    }
                    guard min(contrast(a),contrast(b))>0.18 else { continue }
                    match=p
                    break
                }
                if let match { band.append(match) } else { band.removeAll(keepingCapacity:true) }
                if band.count>longest.count { longest=band }
            }
            if longest.count>=15,let start=longest.first,let end=longest.last {
                let center=longest[longest.count/2]
                notes.append(labels[i]+" narrow high-contrast mark inside the visible face running through "+point(start)+" "+point(center)+" "+point(end)+". Exposed face paint on BOTH sides across \(longest.count*100/64)% of the face width.")
                transverse+=1
                flag(labels[i])
            }
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            print("Online contour probes · \(notes.count-transverse) covered source arcs · \(transverse) internal bands · \(check.count) addressed decisions")
        }
        #endif
        let spread=try planeEdges(marks,labels:labels,face:face,planes:planes,fit:fit,owner:owner,point:point)
        notes+=spread.rows
        for name in spread.check { flag(name) }
        if !positions.isEmpty {
            notes.append("Local positions on your original face planes for F and R. After each address, x,y at 0,10,…,90 percent of the path length from M. * means the stroke was not visible on either side of this point in the composite. The coordinates are rounded. Choose any fractional percentages. If editing a source, its positions will change.")
            notes+=positions
        }
        return (notes,check)
    }

    /// Measure a second-pass drawing using the actual ink, including
    /// clipped pupils and the gradients in the user's editable project.
    /// Output is coordinate and coverage data for the same text artist.
    /// It carries no samples of an imported image or surrounding project.
    /// A whole-head thumbnail can hide the aperture behind one cell.
    /// Read what actually survives iris clipping, brow and overpaint in
    /// the neutral exposure. These are reports, not drawing commands.
    /// Lid paint is behind the aperture. Read back the exposed edge
    /// at sub-grid resolution, after clipping and later paint. A mark
    /// which appears to float may be a deliberate crease. Leave that
    /// distinction and the full stroke geometry to the artist.
    private static func lidBoundary(_ eye:DirectorDetail.Eye,white:Int,marks:[ProductionContour],
                                    labels:[String],fit:DirectorInk.Registration,
                                    owner:(Vec2)->Int?) throws -> (String,[String]) {
        let rows=try DirectorInk.character.layer(eye.fixed,magnification:fit.scale)
        guard let path=rows.last,let shape=DirectorPart("",0,0,path).art.shapes.first,
              let loop=try? DirectorInk.measuredLoop(shape),loop.length>0.01,
              let chart=DirectorInk.arcPositions(shape) else { return ("",[]) }
        let range=(white+1-rows.count)..<white
        guard range.lowerBound>=0,marks.indices.contains(white) else { throw DirectorInk.required }
        var hit=[Int:Int](),gap=[Int:Int](),covered=[Int:Int]()
        var code="",j=1
        // The path may be clockwise or anticlockwise. Measure both
        // banks against the submitted face, never assume a screen side.
        for tick in 0..<80 {
            let arc=(Double(tick)+0.5)*loop.length/80
            while j+1<loop.line.count,loop.distance[j]<arc { j+=1 }
            let a=loop.line[j-1],b=loop.line[j],span=loop.distance[j]-loop.distance[j-1]
            guard span>0 else { return ("",[]) }
            let point=a.lerp(b,(arc-loop.distance[j-1])/span)
            let p=Vec2((point.x-fit.dx)/fit.scale,(point.y-fit.dy)/fit.scale)
            let n=Vec2(a.y-b.y,b.x-a.x)*(1/(span*fit.scale))
            var near:Int?,far:Int?,under:Int?
            for sign in [-1.0,1.0] {
                for offset in [0.65,1.5,3.0,6.0] {
                    let q=p+n*(sign*offset)
                    if marks[white].contains(q) {
                        if under==nil { under=range.reversed().first(where:{ marks[$0].contains(q) }) }
                    } else if let k=owner(q),range.contains(k) {
                        if offset<=1.5 { near=k }
                        else if far==nil { far=k }
                    }
                }
            }
            if tick>0,tick%8==0 { code+=" " }
            if let near { hit[near,default:0]+=1;code+="+" }
            else if let far { gap[far,default:0]+=1;code+="~" }
            else if let under { covered[under,default:0]+=1;code+="x" }
            else { code+="." }
        }
        var notes=[String](),review=[String]()
        for k in range {
            let join=hit[k,default:0],away=gap[k,default:0],lost=covered[k,default:0]
            notes.append(labels[k]+" \(join) near, \(away) beyond gap, \(lost) behind aperture only")
            if lost+away>=5,join*2<lost+away { review.append(labels[k]) }
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            print("Online rim exposure · \(labels[white]) · \(hit.values.reduce(0,+))/80 edge · \(gap.values.reduce(0,+)) separated · \(covered.values.reduce(0,+)) hidden only · \(review.count) to review")
        }
        #endif
        let report="""
        \(labels[white]) last, perimeter positions at 0,10,…90% in your own path order (100%=0%): \(chart).
        Visible fixed ink outside this opening. Each block spans 10% in the same order. + within 1.5 units, ~ found only 3–6 units away, x under the later aperture only, . no matching paint nearby. These probes measure proximity, including deliberate breaks, without prescribing which edges to ink.
        \(code)
        \(notes.joined(separator:"\n"))
        """
        return (report,review)
    }

    // A covered contour can reappear below the complete opening. Sample
    // from the actual lower lid at each abscissa, where a coarse face grid
    // can miss both a sliver and a value plane touching the sclera.
    private static func belowLid(_ box:Rect,slot:Int,marks:[ProductionContour],labels:[String],
                                 fit:DirectorInk.Registration,owner:(Vec2)->Int?) throws -> (String,[String]) {
        guard box.width>0,box.height>0 else { return ("",[]) }
        struct Paint {
            var cells=0,near=0,strong=0,similar=0
            var deep=0,rows=Set<Int>()
            var minX=Double.infinity,maxX = -Double.infinity
            var minY=Double.infinity,maxY = -Double.infinity
        }
        var visible=[Int:Paint]()
        let aperture=marks[slot]
        let width=56,height=40
        let step=box.height/32
        var columns=0
        for x in 0..<width {
            if x%8==0 { try Task.checkCancellation() }
            let u=box.minX+box.width*(Double(x)+0.5)/Double(width)
            // The opening is the artist's filled contour. Take its
            // actual last occupied span, never the bottom of its bounds.
            var edge:Vec2?
            for j in 0..<32 {
                let p=Vec2(u,box.maxY-step*(Double(j)+0.5))
                if aperture.contains(p) { edge=p;break }
            }
            guard let edge else { continue }
            columns+=1
            let white=aperture.color(edge)
            for y in 0..<height {
                let p=Vec2(u,edge.y+step*Double(y+1))
                guard let top=owner(p),top != slot else { continue }
                let label=labels[top]
                guard label.hasPrefix("paths#") || label.hasPrefix("foreground#") || label.contains(".fixed#") else { continue }
                var sample=visible[top] ?? Paint()
                sample.cells+=1
                if y<5 { sample.near+=1 }
                sample.deep=max(sample.deep,y+1)
                sample.rows.insert(y)
                sample.minX=min(sample.minX,u)
                sample.maxX=max(sample.maxX,u)
                sample.minY=min(sample.minY,p.y)
                sample.maxY=max(sample.maxY,p.y)
                let colour=marks[top].color(p)
                func distance(_ a:HexColor.RGBA,_ b:HexColor.RGBA) -> Double {
                    max(abs(a.r-b.r),abs(a.g-b.g),abs(a.b-b.b))*255
                }
                if distance(white,colour)<=30 { sample.similar+=1 }
                if let below=marks.indices.reversed().first(where:{ $0<top && marks[$0].opacity>=0.5 && marks[$0].contains(p) }),
                   distance(marks[below].color(p),colour)>=60 { sample.strong+=1 }
                visible[top]=sample
            }
        }
        guard columns>=16 else { return ("",[]) }
        var output=[String](),check=[String]()
        for id in visible.keys.sorted() {
            guard let sample=visible[id],sample.near>=2,sample.deep>=13,
                  sample.rows.count>=11 else { continue }
            let density=Double(sample.cells)/Double(columns*sample.rows.count)
            let thin=density<=0.16 && sample.strong*2>=sample.cells
            let light=density>=0.38 && sample.similar*4>=sample.cells*3 &&
                // A continuous base face with a similar shade is normal.
                marks[id].bounds.width*marks[id].bounds.height<14*box.width*box.height
            guard thin || light else { continue }
            let coords=[sample.minX,sample.minY,sample.maxX,sample.maxY].enumerated().map { i,n in
                Int((n*fit.scale+(i%2==0 ? fit.dx : fit.dy)).rounded())
            }
            output.append(labels[id]+" "+String(describing:coords)+(thin ? " narrow, high contrast" : " broad, close to opening colour"))
            check.append(labels[id])
            if check.count==2 { break }
        }
        guard !check.isEmpty else { return ("",[]) }
        #if ANIMUSE_GLM_LIVE
        print("Online lower lid review · \(columns) columns · \(check.count) addressed areas · "+check.joined(separator:","))
        #endif
        return ("Visible paint immediately below "+labels[slot]+" [left,top,right,bottom]. Inspect whether a contour reappears as a spike, or a plane merges with the opening. Retain intended tears, strands, accents and shaped light. "+output.joined(separator:" / "),check)
    }
    /// Repeat the lower-lid inspection on the validated, stacked
    /// variants. A problem may have appeared after the first polish.
    /// These names are the original addresses, not compositing rows.
    static func lidSurvey(_ art:VectorArt,labels:[String],drawing:DirectorDetail,
                          fit:DirectorInk.Registration) throws -> ([String],Set<String>) {
        guard art.shapes.count==labels.count else { throw DirectorInk.required }
        let marks=art.shapes.map(ProductionContour.init)
        let reverse=Array(marks.indices.reversed())
        func owner(_ p:Vec2) -> Int? {
            reverse.first { marks[$0].opacity>0.01 && marks[$0].contains(p) }
        }
        var lines=[String](),ids=Set<String>()
        for (i,eye) in drawing.eyes.enumerated() where !eye.fixed.isEmpty {
            guard let slot=labels.firstIndex(of:"eyes[\(i)].fixed#\(eye.fixed.count-1)") else { continue }
            let bounds=DirectorInk.paintBox([art.shapes[slot]])
            let (note,found)=try belowLid(bounds,slot:slot,marks:marks,labels:labels,fit:fit,owner:owner)
            guard !found.isEmpty else { continue }
            lines.append(note)
            ids.formUnion(found)
        }
        return (lines,ids)
    }

    private static func apertureViews(_ art:VectorArt,marks:[ProductionContour],addresses:[String],
                                      drawing:DirectorDetail,fit:DirectorInk.Registration,
                                      owner:(Vec2)->Int?) throws -> (rows:[String],check:[String]) {
        var views=[String](),check=[String]()
        for (i,eye) in drawing.eyes.enumerated() {
            let group="eyes[\(i)]."
            guard !eye.fixed.isEmpty,
                  let white=addresses.firstIndex(of:group+"fixed#"+String(eye.fixed.count-1)),
                  !eye.iris.isEmpty,white+eye.iris.count<marks.count else { throw DirectorInk.required }
            let aperture=DirectorInk.paintBox([art.shapes[white]])
            guard !aperture.isEmpty else { continue }
            let start=white+1,end=start+eye.iris.count
            guard addresses[start]==group+"iris#0" else { throw DirectorInk.required }
            let box=aperture.insetBy(-aperture.width/8,-aperture.height/4)
            let coordinates=[box.minX*fit.scale+fit.dx,box.minY*fit.scale+fit.dy,
                             box.maxX*fit.scale+fit.dx,box.maxY*fit.scale+fit.dy]
            guard coordinates.allSatisfy({ $0.isFinite && abs($0)<1_000_000 }) else { throw DirectorInk.required }
            let bounds=coordinates.map { Int($0.rounded()) }
            var cells=[Int](repeating:0,count:eye.iris.count)
            var opening=0,sclera=0,covered=0,lines=[String]()
            for y in 0..<16 {
                try Task.checkCancellation()
                var line=""
                for x in 0..<24 {
                    let u=box.minX+(Double(x)+0.5)*box.width/24
                    let v=box.minY+(Double(y)+0.5)*box.height/16
                    let p=Vec2(u,v)
                    guard let top=owner(p) else { line+=".";continue }
                    if marks[white].contains(p) {
                        opening+=1
                        if top==white { sclera+=1 }
                        else if top>=start && top<end { cells[top-start]+=1 }
                        else { covered+=1 }
                    }
                    let rgb=marks[top].color(p)
                    let luma=rgb.r*0.2126+rgb.g*0.7152+rgb.b*0.0722
                    line+=String(max(0,min(9,Int(luma*10))))
                }
                lines.append(line)
            }
            guard sclera+covered+cells.reduce(0,+)==opening else { throw DirectorInk.required }
            let boundary=try lidBoundary(eye,white:white,marks:marks,labels:addresses,fit:fit,owner:owner)
            views.append(boundary.0)
            check+=boundary.1
            let lower=try belowLid(aperture,slot:white,marks:marks,labels:addresses,fit:fit,owner:owner)
            if !lower.1.isEmpty {
                views.append(lower.0)
                check+=lower.1
            }
            views.append("""
            \(group) detail at rest \(bounds), 24 by 16, same light scale. Aperture cells \(opening), white visible \(sclera), iris visible by original stroke index \(cells), covered by other layers \(covered). A zero may be sub-pixel.
            \(lines.joined(separator:"\n"))
            """)
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled { print("Online aperture view · \(opening) samples · \(sclera) white · \(cells) moving · \(covered) occluded") }
            #endif
        }
        return (views,check)
    }

    /// Relate the artist's named marks to the actual planes underneath.
    /// Scan at their ordinates, including asymmetric eyes, tilted heads
    /// and the hidden side of a turn. No anatomical landmarks are added.
    private static func featureReadback(_ art:VectorArt,marks:[ProductionContour],labels:[String],
                                        drawing:DirectorDetail,fit:DirectorInk.Registration,
                                        owner:(Vec2)->Int?) throws -> [String] {
        let ids=Set(drawing.faceSurface ?? []).filter { marks.indices.contains($0) && marks[$0].opacity>0 }
        let face=Rect.bounding(points:ids.flatMap { marks[$0].lines.flatMap { $0 } })
        guard !ids.isEmpty,!face.isEmpty,face.width>0,face.height>0 else { return [] }
        func units(_ v:Double) -> Int {
            guard v.isFinite,abs(v)<1_000_000 else { return 0 }
            return Int(v.rounded())
        }
        func x(_ v:Double) -> Int { units(v*fit.scale+fit.dx) }
        func y(_ v:Double) -> Int { units(v*fit.scale+fit.dy) }
        func extent(_ prefix:String) -> Rect? {
            let list=labels.indices.filter { labels[$0].hasPrefix(prefix) }
            let frame=DirectorInk.paintBox(list.map { art.shapes[$0] })
            return frame.isEmpty ? nil : frame
        }
        var notes=[String]()
        var sites=[(String,Rect)]()
        var apertures=[Rect]()
        for (i,eye) in drawing.eyes.enumerated() {
            let group="eyes[\(i)]."
            guard !eye.fixed.isEmpty,let white=labels.firstIndex(of:group+"fixed#\(eye.fixed.count-1)") else { continue }
            let rect=DirectorInk.paintBox([art.shapes[white]])
            guard !rect.isEmpty else { continue }
            apertures.append(rect)
            let span=[x(rect.center.x),y(rect.center.y),units(rect.width*fit.scale),units(rect.height*fit.scale)]
            var seal="eye index \(i), opening [centerX,centerY,width,height] \(span)"
            if let iris=extent(group+"iris#") {
                let fraction=[units(100*iris.width/max(0.0001,rect.width)),units(100*iris.height/max(0.0001,rect.height))]
                seal+=". Visible iris span as % of opening [width,height] \(fraction)"
            }
            notes.append(seal)
            sites.append(("eye \(i)",rect))
            if let brow=extent(group+"brow#") {
                sites.append(("brow \(i)",brow))
            }
            // Measure the two lid boundaries at three abscissae. Use
            // entered path segments, never the rectangular eye box.
            var slices=[[Int]]()
            for u in [0.10,0.50,0.90] {
                let v=rect.minX+rect.width*u
                var crossings=[Double]()
                for line in marks[white].lines {
                    for (a,b) in zip(line,line.dropFirst()) where (a.x>v) != (b.x>v) {
                        crossings.append(a.y+(b.y-a.y)*(v-a.x)/(b.x-a.x))
                    }
                }
                if let a=crossings.min(),let b=crossings.max(),a<b {
                    slices.append([x(v),y(a),y(b)])
                }
            }
            notes.append(labels[white]+" aperture sections [x,top,bottom] \(slices)")
        }
        let lips=extent("mouths[0]#")
        if let lips { sites.append(("rest mouth",lips)) }
        guard !sites.isEmpty else { return [] }
        if apertures.count==2 {
            let sorted=apertures.sorted { $0.center.x<$1.center.x }
            let a=sorted[0],b=sorted[1]
            let offset=b.center-a.center
            let split=[units(100*b.width/max(a.width,0.0001)),units(100*b.height/max(a.height,0.0001))]
            let roll=units(atan2(offset.y,offset.x)*Angle.rad2deg)
            notes.append("Screen right / left opening as % [width,height] \(split), eye line tilt \(roll) degrees.")
            #if ANIMUSE_GLM_LIVE
            print("Online opening proportions · second on screen / first \(split) percent · centre tilt \(roll)°")
            #endif
            notes.append("Eye centre separation [dx,dy] \(units(offset.x*fit.scale)),\(units(offset.y*fit.scale)), open gap \(units((b.minX-a.maxX)*fit.scale)).")
        }
        if let lips,!apertures.isEmpty {
            let c=apertures.reduce(Vec2.zero) { $0+$1.center }*(1/Double(apertures.count))
            let d=lips.center-c
            notes.append("Rest mouth minus mean aperture centre [dx,dy] \(units(d.x*fit.scale)),\(units(d.y*fit.scale)). Surface below lips \(units((face.maxY-lips.maxY)*fit.scale)).")
        }
        let named=sites.map { ($0.0,$0.1.center.y) }
        let levels=(1...9).map { ("section",face.minY+Double($0)*face.height/10) }
        var rows=[String]()
        for (name,v) in named+levels {
            try Task.checkCancellation()
            // Weighted and overlapping fills may have holes. The outer
            // extremes below are not an assertion of continuous paint.
            var covered=[Int](),shown=[Int]()
            for j in 0..<96 {
                let u=face.minX+(Double(j)+0.5)*face.width/96
                let p=Vec2(u,v)
                guard ids.contains(where:{ marks[$0].contains(p) }) else { continue }
                covered.append(x(u))
                if let at=owner(p),ids.contains(at) { shown.append(x(u)) }
            }
            guard let left=covered.first,let right=covered.last else { continue }
            let front=shown.isEmpty ? "covered" : "\(shown[0])…\(shown[shown.count-1])"
            rows.append("\(name) \(y(v)) \(left)…\(right) \(front) \(shown.count)/\(covered.count)")
        }
        #if ANIMUSE_GLM_LIVE
        print("Online face construction · \(apertures.count) openings · \(lips==nil ? 0 : 1) mouth · \(rows.count) sections")
        #endif
        return ["Construction measurements in your local units. No prescribed ratios."] + notes +
            ["Cross sections at your feature centres and across your face planes. Name, y, outer x span under other strokes, exposed span, exposed/inside probes out of 96. Spans can contain gaps."] + rows
    }

    /// Measure cadence on the artist's own exposed edges. A repeated
    /// turn may be deliberate. Report its location, never soften the
    /// drawing, invent a replacement or infer what the shape represents.
    static func outlineStudy(_ marks:[ProductionContour],labels:[String],drawing:DirectorDetail,
                             fit:DirectorInk.Registration) throws -> (rows:[String],check:[String]) {
        guard fit.scale>0,fit.scale.isFinite,marks.count==labels.count else { return ([],[]) }
        let top=Array(marks.indices.reversed().filter { marks[$0].opacity>0.02 })
        let order=drawing.paintOrder
        var findings=[(address:String,summary:String,turns:Int,span:Double)]()
        for (i,id) in order.enumerated() {
            try Task.checkCancellation()
            guard marks.indices.contains(i),labels[i]=="paths#\(id)",drawing.paths.indices.contains(id),
                  marks[i].opacity>0.02,let ink=DirectorInk.Outline(drawing.paths[id]) else { continue }
            let p=ink.knots,box=Rect.bounding(points:p)
            let span=max(box.width,box.height)
            guard span>=135 else { continue }
            func exposed(_ q:Vec2) -> Bool {
                let stage=(q-Vec2(fit.dx,fit.dy))/fit.scale
                var own=false,other=false
                for d in [Vec2(1,0),Vec2(0,1),Vec2(-1,0),Vec2(0,-1),
                          Vec2(0.7,0.7),Vec2(-0.7,0.7),Vec2(0.7,-0.7),Vec2(-0.7,-0.7)] {
                    let point=stage+d*(4/fit.scale)
                    if top.first(where:{ marks[$0].contains(point) })==i { own=true }
                    else { other=true }
                    if own && other { return true }
                }
                return false
            }
            // Use the entered control arms at each join. A long wavy
            // outline made of smooth curves can have a zigzag control
            // polygon despite having no sharp join in the final image.
            func arm(_ slot:Int,_ incoming:Bool) -> Vec2 {
                let end=ink.stops[slot],start=ink.stops[slot-1]+1
                let anchor=incoming ? p[slot] : p[slot-1]
                let ids=incoming ? Array(stride(from:end-3,through:start+1,by:-2)) :
                    Array(stride(from:start+1,through:end-3,by:2))
                for j in ids {
                    guard let x=Double(ink.words[j]),let y=Double(ink.words[j+1]) else { continue }
                    let v=Vec2(x,y)-anchor
                    if v.length>0.5 { return incoming ? -v : v }
                }
                return p[slot]-p[slot-1]
            }
            var run=[Int](),best=[Int](),previous=0.0
            for j in 1..<(p.count-1) {
                let u=arm(j,true).normalized,v=arm(j+1,false).normalized
                let turn=u.perpendicular.dot(v)
                guard min(p[j].distance(to:p[j-1]),p[j].distance(to:p[j+1]))>=8,
                      u.dot(v)<0.55,abs(turn)>0.025,
                      exposed(p[j]) || exposed(p[j]-u*7) || exposed(p[j]+v*7) else {
                    run.removeAll(keepingCapacity:true)
                    continue
                }
                if turn*previous>=0 { run.removeAll(keepingCapacity:true) }
                previous=turn
                run.append(j)
                if run.count>best.count { best=run }
            }
            let repeated=best.count>=4
            guard repeated || (span>=280 && p.count<=18 && p.contains(where:exposed)) else { continue }
            let range=repeated ? (best[0]-1)...(best[best.count-1]+1) : 0...(p.count-1)
            let points=range.map { "\($0)=(\(Int(p[$0].x.rounded())),\(Int(p[$0].y.rounded())))" }
            var line="\(labels[i]) measured knots "+points.joined(separator:" ")
            if repeated {
                let pitch=best.dropFirst(2).map { Int(p[$0].distance(to:p[$0-2]).rounded()) }
                line+=" · \(best.count) exposed alternating sharp joins. Distances between successive like-facing tips \(pitch). Compare their spacing and depth with the sweep of the whole mass. Redraw any accidental sawtooth rhythm or retain a deliberate pattern."
            }
            findings.append((labels[i],line,repeated ? best.count : 0,span))
        }
        let ranked=findings.sorted { a,b in
            if a.turns != b.turns { return a.turns>b.turns }
            if a.span != b.span { return a.span>b.span }
            return a.address<b.address
        }.prefix(4)
        let flagged=ranked.filter { $0.turns>0 }.map(\.address)
        #if ANIMUSE_GLM_LIVE
        print("Online contour rhythm · \(ranked.count) editable outlines · \(flagged.count) alternating runs · \(flagged)")
        #endif
        return (ranked.map(\.summary),flagged)
    }

    static func faceReadback(_ art:VectorArt,addresses:[String],drawing:DirectorDetail,toLocal fit:DirectorInk.Registration) throws -> (text:String,check:[String]) {
        let marks=art.shapes.map(ProductionContour.init)
        guard marks.count==addresses.count,marks.count<=80,fit.scale>0 else { throw DirectorInk.required }
        let reverse=Array(marks.indices.reversed())
        func owner(_ p:Vec2) -> Int? {
            reverse.first { marks[$0].opacity>0 && marks[$0].contains(p) }
        }
        // Accumulate the visible part of each stroke over a clear cel.
        // A faint highlight must not claim the whole cheek underneath it.
        var rows=[String](),grid=[[SurfaceSample]]()
        for y in 0..<40 {
            try Task.checkCancellation()
            var line="",samples=[SurfaceSample]()
            for x in 0..<40 {
                let p=Vec2((Double(x*24+12)-fit.dx)/fit.scale,(Double(y*24+12)-fit.dy)/fit.scale)
                var rgb=SIMD3<Double>.zero,free=1.0,dominant=0.0,at=""
                for j in reverse {
                    let mark=marks[j]
                    guard mark.opacity>0,mark.contains(p) else { continue }
                    let c=mark.color(p)
                    let share=free*max(0,min(1,mark.opacity*c.a))
                    if share>dominant { dominant=share;at=addresses[j] }
                    rgb+=SIMD3(c.r,c.g,c.b)*share
                    free-=share
                    if free<=0 { break }
                }
                if at.isEmpty || 1-free<=0 {
                    line+="."
                    samples.append(.init(address:"",rgb:.zero))
                } else {
                    rgb/=1-free
                    let v=rgb.x*0.21+rgb.y*0.72+rgb.z*0.07
                    line+=String(min(9,max(0,Int(v*10))))
                    samples.append(.init(address:at,rgb:rgb))
                }
            }
            rows.append(line)
            grid.append(samples)
        }
        let areas=try coverageMap(grid,cell:24,scope:"painted head")
        var dim=0,near=0,notes=[String]()
        for (i,item) in marks.enumerated() {
            try Task.checkCancellation()
            let b=DirectorInk.paintBox([art.shapes[i]])
            guard !b.isEmpty else { notes.append(addresses[i]+" fully masked");continue }
            let box=[b.minX*fit.scale+fit.dx,b.minY*fit.scale+fit.dy,b.maxX*fit.scale+fit.dx,b.maxY*fit.scale+fit.dy]
            guard box.allSatisfy({ $0.isFinite && abs($0)<1_000_000 }) else { throw DirectorInk.required }
            // Report isolated areas and jumps in light at the actual
            // contour. No model-independent "skin" palette is assumed.
            // Fine accents retain their exact address, even below grid size.
            var edges=[Double](),under=[Int:Int]()
            let line=LiveCloth.polygon(art.shapes[i])
            let epsilon=1.5/fit.scale
            if let origin=line.last,line.count>=3 {
                var previous=origin
                let stride=max(1,line.count/24)
                for (k,q) in line.enumerated() {
                    defer { previous=q }
                    let axis=q-previous
                    guard k%stride==0,axis.length>1e-6 else { continue }
                    let normal=Vec2(-axis.y,axis.x)*(epsilon/axis.length)
                    let center=q.lerp(previous,0.5)
                    let a=center-normal,b=center+normal
                    let left=owner(a),right=owner(b)
                    guard (left==i) != (right==i) else { continue }
                    let inside=left==i ? a : b,outside=left==i ? b : a
                    guard let beside=(left==i ? right : left),beside<i else { continue }
                    let x=item.color(inside),y=marks[beside].color(outside)
                    let delta=0.2126*(x.r-y.r)+0.7152*(x.g-y.g)+0.0722*(x.b-y.b)
                    edges.append(delta)
                    under[beside,default:0]+=1
                }
            }
            var count=0,visible=0,over=[Int:Int](),weak=0
            for y in 0..<8 {
                for x in 0..<8 {
                    let p=Vec2(b.minX+(Double(x)+0.5)*b.width/8,b.minY+(Double(y)+0.5)*b.height/8)
                    guard item.contains(p),let top=owner(p) else { continue }
                    count+=1
                    guard top==i else { over[top,default:0]+=1;continue }
                    visible+=1
                    guard let prior=reverse.first(where:{ $0<i && marks[$0].contains(p) }) else { continue }
                    let c=item.color(p),d=marks[prior].color(p)
                    if max(abs(c.r-d.r),abs(c.g-d.g),abs(c.b-d.b))*255<18 { weak+=1 }
                }
            }
            let bounds=box.map { Int($0.rounded()) }
            var text=addresses[i]+" "+String(describing:bounds)
            if count>0 {
                text+=" \(visible)/\(count)"
                if visible*4<count,let k=over.keys.sorted().max(by:{ (over[$0] ?? 0)<(over[$1] ?? 0) }) {
                    text+=" under "+addresses[k]
                    dim+=1
                }
                if visible>=3,weak*2>=visible { text+=" faint";near+=1 }
            }
            if edges.count>=3 {
                let value=Int((edges.reduce(0,+)/Double(edges.count)*255).rounded())
                text+=" edge ΔY \(value)"
                if let base=under.keys.sorted().max(by:{ under[$0,default:0]<under[$1,default:0] }),
                   (under[base] ?? 0)*5>=edges.count*4 {
                    text+=" mainly against "+addresses[base]
                }
                // Radial spread relative to the fitted ellipse describes
                // geometry only. It never selects a replacement stroke.
                if box[2]-box[0]>=45,box[3]-box[1]>=45,line.count>=8 {
                    let distances=line.map { q in hypot(2*(q.x-b.center.x)/b.width,2*(q.y-b.center.y)/b.height) }
                    if distances.allSatisfy({ (0.90...1.10).contains($0) }) { text+=" oval contour" }
                }
            }
            notes.append(text)
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled { print("Online portrait readback · \(notes.count) marks · \(dim) largely covered · \(near) low contrast") }
        #endif
        let views=try apertureViews(art,marks:marks,addresses:addresses,drawing:drawing,fit:fit,owner:owner)
        let construction=try featureReadback(art,marks:marks,labels:addresses,drawing:drawing,fit:fit,owner:owner)
        let crossing=try surfaceCrossings(art,marks:marks,labels:addresses,drawing:drawing,fit:fit)
        let outline=try outlineStudy(marks,labels:addresses,drawing:drawing,fit:fit)
        let text="""
        Visible head and resting mouth on the local 960 square. Grid cells are 24 units, y down. Dot is empty. Values range from 0 dark to 9 light. A small accent may lie between cell centres.
        \(rows.joined(separator:"\n"))
        \(areas.joined(separator:"\n"))
        \(views.rows.joined(separator:"\n"))
        \(construction.joined(separator:"\n"))
        Per address [left,top,right,bottom] after clipping, visible/inside probes in an independent 8 by 8 sample of that shape. Under identifies a covering stroke. Faint means little colour difference from the underlying paint. Both can be intentional.
        Edge ΔY is the signed mean brightness jump in 0…255 units from visible neighbouring paint into that contour. Positive means brighter. An oval or an isolated value can be intentional. Judge whether each prominent shape belongs to the chosen surface and whether it is attached to the form in this view.
        \(notes.joined(separator:"\n"))
        \(crossing.rows.joined(separator:"\n"))
        \(outline.rows.joined(separator:"\n"))
        """
        return (text,crossing.check+views.check+outline.check)
    }

    private struct SurfaceSample {
        let address:String
        let rgb:SIMD3<Double>
    }

    /// Give the artist visible areas after masks, occluders and glaze.
    /// Measure broad unmodulated regions separately from stroke counts.
    /// The input is the sampled composite, never an existing background.
    private static func coverageMap(_ grid:[[SurfaceSample]],cell:Int=40,scope:String="screen") throws -> [String] {
        guard let width=grid.first?.count,width>0,!grid.isEmpty,
              grid.allSatisfy({ $0.count==width }) else { return [] }
        var area=[String:Int]()
        for row in grid {
            for point in row where !point.address.isEmpty { area[point.address,default:0]+=1 }
        }
        let total=area.values.reduce(0,+)
        guard total>0,cell>0 else { return [] }
        let sorted=area.keys.sorted {
            let a=area[$0,default:0],b=area[$1,default:0]
            return a==b ? $0<$1 : a>b
        }
        var output=["Dominant visible paint, sampled share of the \(scope) using the original addresses. A translucent overlap is attributed to the strongest contributing plate."]
        let portions=sorted.prefix(12).compactMap { name -> String? in
            let percent=100*area[name,default:0]/total
            return percent<1 ? nil : name+" \(percent)%"
        }
        output.append(portions.joined(separator:", "))
        typealias RGB=SIMD3<Double>
        func low(_ a:RGB,_ b:RGB) -> RGB { RGB(min(a.x,b.x),min(a.y,b.y),min(a.z,b.z)) }
        func high(_ a:RGB,_ b:RGB) -> RGB { RGB(max(a.x,b.x),max(a.y,b.y),max(a.z,b.z)) }
        func similar(_ a:RGB,_ b:RGB) -> Bool { max(a.x-b.x,a.y-b.y,a.z-b.z)<=12.0/255.0 }
        var best=[String:(cells:Int,box:[Int])]()
        for top in grid.indices {
            try Task.checkCancellation()
            var lo=grid[top].map(\.rgb),hi=lo
            var same=Array(repeating:true,count:width)
            for end in top..<grid.count {
                for x in 0..<width where same[x] {
                    let sample=grid[end][x]
                    lo[x]=low(lo[x],sample.rgb)
                    hi[x]=high(hi[x],sample.rgb)
                    same[x] = !sample.address.isEmpty && sample.address==grid[top][x].address && similar(hi[x],lo[x])
                }
                if end==top { continue }
                for x in 0..<width where same[x] {
                    let key=grid[top][x].address
                    var a=lo[x],b=hi[x],right=x
                    while right<width,same[right],grid[top][right].address==key {
                        let nextA=low(a,lo[right]),nextB=high(b,hi[right])
                        guard similar(nextB,nextA) else { break }
                        a=nextA
                        b=nextB
                        right+=1
                    }
                    let n=(right-x)*(end-top+1)
                    if right-x>=3,n*50>=total,n>(best[key]?.cells ?? 0) {
                        best[key]=(n,[x*cell,top*cell,right*cell,(end+1)*cell])
                    }
                }
            }
        }
        let regions=best.keys.sorted {
            let a=best[$0]?.cells ?? 0,b=best[$1]?.cells ?? 0
            return a==b ? $0<$1 : a>b
        }
        for key in regions.prefix(5) {
            guard let entry=best[key] else { continue }
            output.append(key+" nearly uniform over \(entry.box) (up to 12/255 channel variation, \(100*entry.cells/total)% of the \(scope)).")
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            let largest=best.values.map(\.cells).max() ?? 0
            print("Online colour spans · \(area.count) dominant surfaces · \(regions.count) broad fields · largest \(100*largest/total)% · \(scope)")
        }
        #endif
        return output
    }

    /// Report the two intersections of opposite edges, in stage
    /// coordinates. Parallel sides and multiple perspectives are valid.
    /// No common horizon or camera model is imposed on the drawing.
    private func convergence() throws -> String {
        func cross(_ a:Vec2,_ b:Vec2) -> Double { a.x*b.y-a.y*b.x }
        func pair(_ p:Vec2) -> String { "\(Int(p.x.rounded())),\(Int(p.y.rounded()))" }
        func meeting(_ a:Vec2,_ b:Vec2,_ c:Vec2,_ d:Vec2) -> String {
            let x=b-a,y=d-c
            let det=cross(x,y)
            if abs(det)<0.0001*x.length*y.length { return "parallel" }
            let p=a+x*(cross(c-a,y)/det)
            return abs(p.x)<100000 && abs(p.y)<100000 ? pair(p) : "distant"
        }
        var choices=[(area:Double,layer:Int,slot:Int,text:String)]()
        for (i,plate) in pieces.enumerated() {
            try Task.checkCancellation()
            let art=DirectorPart("",0,0,plate.paths.joined(separator:"\n")).art
            guard art.shapes.count==plate.paths.count else { continue }
            for (k,shape) in art.shapes.enumerated() {
                let cmds=shape.commands
                guard cmds.count==5,case let .move(a)=cmds[0],case let .line(b)=cmds[1],
                      case let .line(c)=cmds[2],case let .line(d)=cmds[3],case .close=cmds[4] else { continue }
                let area=abs(cross(c-a,d-b))*0.5
                guard area>=1600,abs(cross(b-a,d-c))>1 || abs(cross(c-b,a-d))>1,
                      (try? PointGroupEdit.PatchProjection(corners:[a,b,c,d],side:960)) != nil else { continue }
                let message="\(i)#\(k) \(pair(a)) \(pair(b)) \(pair(c)) \(pair(d)) → \(meeting(a,b,c,d)) / \(meeting(b,c,d,a))"
                choices.append((area,i,k,message))
            }
        }
        guard !choices.isEmpty else { return "" }
        let selected=choices.sorted { a,b in
            if a.area != b.area { return a.area>b.area }
            return a.layer==b.layer ? a.slot<b.slot : a.layer<b.layer
        }.prefix(12)
        #if ANIMUSE_GLM_LIVE
        if GLM54LiveTest.enabled { print("Online set projections · \(selected.count) measured planes · \(choices.count) eligible") }
        #endif
        return """

        Your actual perspective planes, including any hidden edges. Layer#path, four vertices in paint order, then the intersection of the 1st and 3rd edges / that of the 2nd and 4th. "parallel" includes very small angle differences. For planes meant to recede together, compare the directions first. Check conflicting convergence against your composition and revise the offending edges in edits. Leave deliberately different local orientations alone. A run can use quad:[pathIndex] on the same layer to follow that exact surface.
        """+"\n"+selected.map(\.text).joined(separator:"\n")
    }

    /// The artist receives measurements from the actual composited
    /// drawing. In particular, an almost fully covered group can still
    /// pass the gross visibility test. Include the neighboring strokes
    /// on that same plane, even when they weren't selected for tracking.
    func inkReadback() throws -> String {
        let plates=try productionPlates(layers(),requireDepth:false)
        let base=HexColor.parse(background)
        var report=[String]()
        var map=[String:Int]()
        for (i,piece) in pieces.enumerated() {
            guard map.updateValue(i,forKey:piece.name)==nil else { throw DirectionFailure("请为每个景层指定不同的名称。") }
        }
        var sampled=0,reports=0
        var focusEdges=[(plane:Int,row:Int,source:Int)](),otherEdges=focusEdges,still=focusEdges
        for (i,layer) in plates.enumerated() {
            try Task.checkCancellation()
            guard let id=map[layer.name] else { continue }
            let rows=(pieces[id].inserts ?? [])+(pieces[id].gaze ?? [])
            var selected=Set<Int>()
            func note(_ read:Occlusion,_ label:String) {
                var text="Layer \(id) "+label+" exposed \(read.exposed)/\(read.samples)"
                if let k=read.obstruction,let at=map[plates[k].name] {
                    text+=" behind layer \(at)"
                    if let stroke=read.stroke,stroke>=0 { text+=" path \(stroke)" }
                }
                if let b=read.covered {
                    let q=[b.minX,b.minY,b.maxX,b.maxY].map { Int($0.rounded()) }
                    text+=" covered at \(q)"
                }
                report.append(text)
            }
            for row in rows.prefix(16) where row.count>=3 {
                let n=row.count,a=row[n-2],count=row[n-1]
                guard layer.ink.indices.contains(a),count>0,count<=layer.ink.count-a else { continue }
                let run=a..<(a+count)
                selected.formUnion(run)
                let read=Self.readFocus(run,in:i,plates:plates)
                note(read,"shot \(row[0]) paths \(a)…\(run.upperBound-1)")
            }
            if selected.isEmpty,pieces[id].movement==nil {
                for j in layer.ink.indices { still.append((i,j,id)) }
                continue
            }
            for j in layer.ink.indices {
                if selected.contains(j) { focusEdges.append((i,j,id)) }
                else { otherEdges.append((i,j,id)) }
            }
            for j in layer.ink.indices.prefix(112) where sampled<192 && reports<18 {
                let read=Self.readFocus(j..<(j+1),in:i,plates:plates,coarse:true)
                sampled+=1
                guard read.samples>=5,read.exposed*4<=read.samples*3 else { continue }
                note(read,"path \(j)")
                reports+=1
            }
        }
        var values=[String](),grid=[[SurfaceSample]](),area=[String:Int]()
        for y in 0..<27 {
            try Task.checkCancellation()
            var line="",samples=[SurfaceSample]()
            for x in 0..<48 {
                let p=Vec2(Double(40*x+20),Double(40*y+20))
                var rgb=SIMD3(base.r,base.g,base.b)
                var owner="canvas",contribution=1.0
                for plate in plates {
                    guard let (slot,pigment)=plate.hit(p) else { continue }
                    let a=pigment.a*plate.opacity
                    contribution*=1-a
                    if a>contribution,let id=map[plate.name] {
                        owner="layer \(id) path \(slot)"
                        contribution=a
                    }
                    rgb=rgb*(1-a)+SIMD3(pigment.r,pigment.g,pigment.b)*a
                }
                let c=rgb.x*0.21+rgb.y*0.72+rgb.z*0.07
                line+=String(max(0,min(9,Int(c*10))))
                samples.append(.init(address:owner,rgb:rgb))
                area[owner,default:0]+=1
            }
            grid.append(samples)
            values.append(line)
        }
        // Static sets without inserts or movement used to skip all
        // boundary tests. Give their most visible forms a share of
        // the existing budget. Preserve priority for directed inserts.
        func cells(_ id:Int,_ row:Int) -> Int { area["layer \(id) path \(row)"] ?? 0 }
        let ordered=still.sorted { a,b in
            let first=cells(a.source,a.row),second=cells(b.source,b.row)
            if first != second { return first>second }
            return a.source==b.source ? a.row<b.row : a.source<b.source
        }
        let candidates=focusEdges+otherEdges+ordered
        for item in ordered.prefix(64) where sampled<192 && reports<18 {
            try Task.checkCancellation()
            let j=item.row
            let read=Self.readFocus(j..<(j+1),in:item.plane,plates:plates,coarse:true)
            sampled+=1
            guard read.samples>=5,read.exposed*4<=read.samples*3 else { continue }
            var text="Layer \(item.source) path \(j) exposed \(read.exposed)/\(read.samples)"
            if let k=read.obstruction,let blocker=map[plates[k].name] {
                text+=" behind layer \(blocker)"
                if let r=read.stroke,r>=0 { text+=" path \(r)" }
            }
            report.append(text)
            reports+=1
        }
        #if ANIMUSE_GLM_LIVE
        print("Online static scene edges · \(ordered.count) static paths · \(min(96,candidates.count)) total paths to inspect")
        #endif
        report+=try Self.boundaryNotes(plates,base:base,candidates:candidates)
        report+=try registeredLineReadback(plates,base:base,source:map)
        report+=try Self.coverageMap(grid)
        let planes=try convergence()
        if !planes.isEmpty { report.append(planes) }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled { print("Online scene readback · \(sampled) path probes · \(reports) occlusion notes · \(Set(values.joined()).count) values") }
        #endif
        return """
        Visible composite of your current set at rest, no actors. The 48 by 27 grid samples the centre of each 40 pixel cell, 0 dark to 9 light. Thin marks may not register. For focus and movement, exposed counts samples where the selected ink contributes at least 6%. Blockers refer to zero-based layer and path indices. Covered boxes give [left,top,right,bottom] in the set. Preserve deliberate occlusion. Resolve any unintended loss of story information in your drawing.
        \(values.joined(separator:"\n"))
        \(report.joined(separator:"\n"))
        """
    }

    private func productionPlates(_ native:[Layer],requireDepth:Bool=true) throws -> [ProductionPiece] {
        func fail(_ why:String) -> DirectionFailure {
            DirectionFailure("精制原画未通过本机景层核验（"+why+"），不以默认布景替代。")
        }
        let cutouts=Dictionary(uniqueKeysWithValues:native.filter { $0.tags.contains("film-set-cutout") }.map { ($0.id,$0) })
        var plates=[ProductionPiece]()
        var budget=24_000
        for layer in native.sorted(by:{ $0.order<$1.order }) where layer.tags.contains("film-original-set") {
            try Task.checkCancellation()
            guard let raw=pieces.first(where:{ $0.name==layer.name }),(!requireDepth || raw.depth != nil), let art=layer.art else {
                throw fail("景层名称、可编辑图层或景深标记缺失")
            }
            let shapes=art.shapes.map(ProductionContour.init)
            let holes=layer.maskStencils.compactMap({ cutouts[$0.source]?.art }).flatMap { $0.shapes.map(ProductionContour.init) }
            budget -= (shapes+holes).reduce(0) { $0+$1.points }
            guard budget>=0 else { throw fail("绘制曲线过密，超过手机校核预算；尽量合并同色细碎路径") }
            plates.append(.init(name:layer.name,depth:raw.depth ?? .mid,foreground:raw.foreground==true,
                opacity:layer.anim.opacity.value(at:0),ink:shapes,holes:holes))
        }
        guard plates.count==pieces.count else { throw fail("缺少原生图层") }

        return plates
    }

    // A brush may put a very small source behind a painted ridge or
    // crossbar. Find the nearest clear disk directly above it. Never
    // move an authored layer or attempt this on an expanded project.
    // Test a distant light against the plates that can actually be
    // present during a gaze or ignition. Unknown timing keeps the
    // occluder. A decorative light may show through between passes.
    private func absentAtBeacon(_ light:Piece) -> Set<String> {
        var beats=light.watch ?? []
        if let shot=light.lampOn { beats.append(shot) }
        return Set(pieces.compactMap { piece -> String? in
            guard let travel=piece.transit?.travel,travel.first>0 else { return nil }
            let end=travel.last ?? travel.first
            guard end>=travel.first else { return nil }
            if beats.isEmpty { return travel.action == .pass ? piece.name : nil }
            let away=beats.allSatisfy { shot in
                (shot>0 && shot<travel.first && travel.action != .depart) ||
                (shot>end && travel.action != .arrive)
            }
            return away ? piece.name : nil
        })
    }

    func beaconLifts() throws -> [String:Int] {
        let plates=try productionPlates(layers())
        var shifts=[String:Int]()
        for i in plates.indices {
            let plate=plates[i]
            guard let light=pieces.first(where:{ $0.name==plate.name && $0.lights?.first?.field == .beacon }),
                  plate.ink.count==5,let disk=plate.ink.last else { continue }
            let centre=disk.bounds.center,r=disk.bounds.width*0.5
            let absent=absentAtBeacon(light)
            let front=plates.dropFirst(i+1).filter { !absent.contains($0.name) }
            let probes=[Vec2.zero,Vec2(r,0),Vec2(-r,0),Vec2(0,r),Vec2(0,-r)]
            for lift in 0...48 {
                try Task.checkCancellation()
                let c=centre-Vec2(0,Double(lift))
                if c.y<r { break }
                let open=probes.allSatisfy { offset in
                    var alpha=1.0
                    for other in front {
                        if let (_,pigment)=other.hit(c+offset) {
                            alpha *= 1-other.opacity*pigment.a
                            if alpha<0.65 { return false }
                        }
                    }
                    return true
                }
                if open {
                    if lift>0 { shifts[plate.name]=lift }
                    break
                }
            }
        }
        return shifts
    }

    /// Report what a NEW opaque mark could contribute after the
    /// existing paint stack. Never choose its layer, geometry or value.
    struct SupportReport:Sendable {
        struct Hit:Sendable {
            let layer,path:Int
            let x:Double
            let y:Int
        }
        let hits:[Hit]
        let points:[FootProbe]
        let layers:[Int]
        let evidence:String
    }
    private func supportReport(_ probes:[FootProbe],plates:[ProductionPiece]) throws -> SupportReport {
        let eligible=Set(repairLayers)
        var common=eligible
        var paint=[SupportReport.Hit]()
        let lookup=plates.map { item in pieces.firstIndex { $0.name==item.name } ?? -1 }
        guard !lookup.contains(-1) else { throw DirectorInk.required }
        let base=HexColor.parse(background)
        var notes=[String](),bytes=0
        func rgb(_ v:HexColor.RGBA) -> String {
            let n=[v.r,v.g,v.b].map { Int((min(1,max(0,$0))*255).rounded()) }
            return String(format:"%02X%02X%02X",n[0],n[1],n[2])
        }
        for probe in probes {
            try Task.checkCancellation()
            var possible=Set<Int>()
            for y in probe.y.map({ [$0] }) ?? [846,876,906] {
                let q=Vec2(probe.x,Double(y))
                let hits=plates.map { $0.hit(q) }
                var light=base,below=[HexColor.RGBA]()
                for (i,plate) in plates.enumerated() {
                    below.append(light)
                    if let (_,ink)=hits[i] {
                        let a=plate.opacity*ink.a
                        light = .init(r:light.r+(ink.r-light.r)*a,g:light.g+(ink.g-light.g)*a,
                                      b:light.b+(ink.b-light.b)*a,a:1)
                    }
                }
                var front=1.0,rows=[String](),blockers=[String]()
                for i in plates.indices.reversed() {
                    let id=lookup[i],weight=front*plates[i].opacity
                    if eligible.contains(id),weight>=0.20 {
                        possible.insert(id)
                        // The comparison is to all underlying planes,
                        // excluding the plate that would receive this mark.
                        let step=Int(ceil(0.045*255/weight+0.5))
                        let prior=hits[i].map { rgb($0.1) } ?? "-"
                        rows.append("\(id) \(rgb(below[i])) \(step) \(Int((100*weight).rounded()))% \(prior)")
                    }
                    if let (path,tint)=hits[i] {
                        let a=plates[i].opacity*tint.a
                        if a>0.01 { blockers.append("\(id)#\(path)@\(Int((a*100).rounded()))%") }
                        if front*a>=0.01 {
                            // Only return strokes with a real contribution
                            // through both internal and scene overpainting.
                            var transmission=front*plates[i].opacity
                            for k in plates[i].ink.indices.reversed() where transmission>=0.01 {
                                let mark=plates[i].ink[k]
                                guard mark.contains(q) else { continue }
                                let share=mark.opacity*mark.color(q).a
                                if transmission*share>=0.01 {
                                    paint.append(.init(layer:id,path:k,x:probe.x,y:y))
                                }
                                transmission*=1-share
                            }
                        }
                        front*=1-a
                    }
                }
                if bytes<6800 {
                    let line="(\(probe.x),\(y)) stack \(blockers.prefix(5).joined(separator:",")) options [\(rows.joined(separator:" / "))]"
                    notes.append(line)
                    bytes+=line.utf8.count
                }
            }
            common.formIntersection(possible)
        }
        #if ANIMUSE_GLM_LIVE
        if GLM54LiveTest.enabled { print("Online support exposure · \(probes.count) sites · \(common.sorted()) reachable layers") }
        #endif
        return SupportReport(hits:paint,points:probes,layers:common.sorted(),evidence:notes.joined(separator:"\n"))
    }

    private typealias CompositeHit = (plate:Int,contour:Int,weight:Double,delta:Double)
    private func readable(_ hit:CompositeHit) -> Bool { hit.weight>=0.20 && hit.delta>=0.045 }
    private func composite(at point:Vec2,plates:[ProductionPiece],over initial:HexColor.RGBA,
                           offstage:Set<Int> = []) -> [CompositeHit] {
        func delta(_ a:HexColor.RGBA,_ b:HexColor.RGBA) -> Double {
            max(abs(a.r-b.r),max(abs(a.g-b.g),abs(a.b-b.b)))
        }
        var hits=[CompositeHit]()
        var color=initial
        for (i,plate) in plates.enumerated() where !offstage.contains(i) {
            guard let (shape,ink)=plate.hit(point) else { continue }
            let alpha=plate.opacity*ink.a
            guard alpha>0 else { continue }
            let q=1-alpha,contrast=delta(color,ink)
            if alpha>=1 { hits.removeAll(keepingCapacity:true) }
            else {
                for j in hits.indices { hits[j].weight *= q; hits[j].delta *= q }
            }
            hits.append((i,shape,alpha,contrast*alpha))
            color = .init(r:color.r*q+ink.r*alpha,g:color.g*q+ink.g*alpha,b:color.b*q+ink.b*alpha,a:1)
        }
        return hits
    }

    // Two overlapping surfaces may have identical paint. Comparing
    // only the front surface against the next one then reports zero
    // contrast even if both stand out against the distance. Measure a
    // second composite without the supporting planes. Keep all masks,
    // foreground coverage, and the per-layer visible weight threshold.
    private func supportHit(at point:Vec2,plates:[ProductionPiece],base:HexColor.RGBA) -> CompositeHit? {
        func candidate(_ i:Int) -> Bool { !plates[i].foreground && plates[i].depth != .far }
        let hits=composite(at:point,plates:plates,over:base)
        if let direct=hits.last(where:{ candidate($0.plate) && readable($0) }) { return direct }
        guard issuedInk==true,let exposed=hits.last(where:{ candidate($0.plate) && $0.weight>=0.20 }) else { return nil }
        var all=SIMD3(base.r,base.g,base.b),rest=all,count=0
        for (i,layer) in plates.enumerated() {
            guard let (_,colour)=layer.hit(point) else { continue }
            let a=layer.opacity*colour.a
            guard a>0 else { continue }
            let paint=SIMD3(colour.r,colour.g,colour.b)*a
            all=all*(1-a)+paint
            if candidate(i) { count+=1 }
            else { rest=rest*(1-a)+paint }
        }
        guard count>=2 else { return nil }
        let delta=all-rest
        let hit:CompositeHit=(exposed.plate,exposed.contour,exposed.weight,max(abs(delta.x),abs(delta.y),abs(delta.z)))
        return readable(hit) ? hit : nil
    }

    // Use the exposure data that actually goes into Layer, including
    // attachment runs, held cuts and the model's local deformation.
    // The check changes neither the staging nor the drawing.
    func checkMovingSupport(_ native:[Layer],landings:[Landing],clock:FrameClock) throws {
        guard issuedInk==true,!landings.isEmpty,pieces.contains(where:{ $0.movement != nil }) else { return }
        let rest=try productionPlates(native)
        let background=HexColor.parse(self.background)
        var moving=[(slot:Int,id:Int,layer:Layer)]()
        for (slot,plate) in rest.enumerated() {
            guard let id=pieces.firstIndex(where:{ $0.name==plate.name }),pieces[id].movement != nil else { continue }
            guard let layer=native.first(where:{ $0.name==plate.name && $0.tags.contains("film-original-set") }),
                  layer.hasPointKeys else { throw DirectorInk.required }
            moving.append((slot,id,layer))
        }
        func support(_ plates:[ProductionPiece],_ p:Vec2) -> CompositeHit? {
            supportHit(at:p,plates:plates,base:background)
        }
        var samples=0,changed=Set<Int>(),notes=[String]()
        for (j,site) in landings.enumerated() {
            let n=site.cut.count-1
            guard n>0 else { throw DirectorInk.required }
            // Sample both real exposures and exact fractional keys. A
            // moving set can hold its last pose through a later visit.
            let start=Double(site.cut.lowerBound)
            var offsets=Set([0.0,Double(n)])
            for item in moving {
                for key in pieces[item.id].movement?.keys ?? [] where key[0]==j+1 {
                    let t=Double(n)*Double(key[1])/100
                    offsets.insert(t)
                }
            }
            let ordered=offsets.sorted()
            for (a,b) in zip(ordered,ordered.dropFirst()) {
                offsets.insert(((a+b)*0.5).rounded())
            }
            for t in stride(from:0,through:n,by:max(1,n/8)) { offsets.insert(Double(t)) }
            for t in offsets.sorted() {
                try Task.checkCancellation()
                var exposed=rest
                let time=(start+t)/clock.rate
                for item in moving {
                    guard let art=item.layer.vectorArt(at:time) else { throw DirectorInk.required }
                    let ref=rest[item.slot]
                    exposed[item.slot]=ProductionPiece(name:ref.name,depth:ref.depth,foreground:ref.foreground,
                        opacity:ref.opacity,ink:art.shapes.map(ProductionContour.init),holes:ref.holes)
                }
                for path in site.paths {
                    let x=path.start+(path.end-path.start)*(t/Double(n))
                    let p=Vec2(x,Double(path.y))
                    samples+=1
                    // A passing edge is not a lost platform. Keep a
                    // two-pixel tolerance inside the original contact.
                    guard support(exposed,p)==nil,
                          let prior=support(rest,p),
                          support(exposed,p+Vec2(-2,1))==nil,
                          support(exposed,p+Vec2(2,1))==nil else { continue }
                    var blame=[Int]()
                    for item in moving {
                        if item.slot==prior.plate {
                            blame.append(item.id)
                        } else {
                            var restored=exposed
                            restored[item.slot]=rest[item.slot]
                            if support(restored,p) != nil { blame.append(item.id) }
                        }
                    }
                    if blame.isEmpty { blame=moving.map { $0.id } }
                    if !Set(blame).isSubset(of:changed) || notes.count<3 {
                        let percent=Int((t*100/Double(n)).rounded())
                        let point="[\(Int(x.rounded())),\(path.y)]"
                        notes.append("本场第 \(j+1) 镜 \(percent)% 的 \(point) 从 \(rest[prior.plate].name)#\(prior.contour) 变为无可见承托面，核对层 \(blame)。")
                    }
                    changed.formUnion(blame)
                }
            }
        }
        #if ANIMUSE_GLM_LIVE
        if GLM54LiveTest.enabled {
            print("Online moving support · \(moving.count) moving · \(samples) probes · lost on \(changed.sorted())")
        }
        #endif
        if !changed.isEmpty {
            let reason="movement 使演员脚下的着色消失。核对 run=[首笔,笔数] 的范围和第六列缩放百分数，保持原尺寸写 100。若只有局部变化，请保留承托笔迹。由你重新指定运动，保留原事件。"
            throw DirectionFailure(reason+notes.joined(separator:"\n"),redraw:.track(changed.sorted(),landings.count))
        }
    }

    /// Takes the actual vectors returned by layers(), including its hidden
    /// subtractive masks and layer opacity. Measure their visible contribution
    /// after painting, so labels, control-point bounds and hidden copies
    /// alone cannot qualify a scene.
    func measureProduction(_ native:[Layer],marks:[Int],ground:[FootProbe] = []) throws -> ProductionEvidence {
        func fail(_ why:String,planes:Bool=false) -> DirectionFailure {
            DirectionFailure("精制原画未通过本机景层核验（"+why+"），不以默认布景替代。",redraw:planes && issuedInk==true ? .planes : nil)
        }
        guard !marks.isEmpty,marks.count<=77,marks.allSatisfy({ (12...88).contains($0) }),
              ground.count<=216,ground.allSatisfy({ (2304...16896).contains($0.tenths) && (520...1079).contains($0.y ?? -1) }) else {
            throw fail("演员站位须在画宽的 12% 至 88% 之间")
        }
        guard pieces.allSatisfy({ $0.depth != nil && ($0.foreground != true || $0.depth == .near) }) else {
            throw fail("景深缺失或前景标记错误。每件必须写 depth，值为 far、mid 或 near。仅 near 可用 foreground:true",planes:true)
        }
        guard let landmark,!landmark.isEmpty,landmark.count<=48,
              pieces.filter({ $0.name==landmark && (issuedInk==true || $0.depth == .mid) }).count==1 else {
            throw fail(issuedInk==true ? "landmark 必须指向一件确实存在且名称唯一的图层" :
                "中景 landmark 必须指向一件确实存在且名称唯一的 mid 图层",planes:true)
        }
        let levels:[Piece.Depth]=[.far,.mid,.near]
        let sorted=pieces.compactMap { row in row.depth.flatMap { levels.firstIndex(of:$0) } }
        guard issuedInk==true || Set(sorted).count==3 else {
            let absent=levels.indices.filter { !sorted.contains($0) }.map { levels[$0].rawValue }
            throw fail("缺少景深 "+absent.joined(separator:" / ")+"。请从后到前画出三种可见景层。",planes:true)
        }
        if sorted != sorted.sorted() {
            throw DirectionFailure("现有布景的绘制顺序打乱了景深。请保持原有笔画，将图层按 far、mid、near 从后到前排列，同一深度保留正确的遮挡关系。",redraw:issuedInk==true ? .stacking : nil)
        }

        let plates=try productionPlates(native)
        let base=HexColor.parse(background)
        func delta(_ a:HexColor.RGBA,_ b:HexColor.RGBA) -> Double {
            max(abs(a.r-b.r),max(abs(a.g-b.g),abs(a.b-b.b)))
        }
        func evaluate(_ point:Vec2,offstage:Set<Int> = []) -> [CompositeHit] {
            composite(at:point,plates:plates,over:base,offstage:offstage)
        }

        // All moving plates share a journey clock. The stop drawing
        // alone may cover the entire skyline. At either real endpoint
        // a vehicle can be outside the overscan, never a parked one.
        var endpoints=[Set<Int>]()
        for beginning in [true,false] {
            var absent=Set<Int>()
            for piece in pieces {
                guard let action=piece.transit?.travel?.action,
                      beginning ? action != .depart : action != .arrive,
                      let i=plates.firstIndex(where:{ $0.name==piece.name }) else { continue }
                absent.insert(i)
            }
            if !absent.isEmpty,!endpoints.contains(absent) { endpoints.append(absent) }
        }
        var iconSamples=0
        var iconContours=Set<Int>()
        var iconSwatches=Set<HexColor.RGBA>()
        var exposed=Array(repeating:0,count:plates.count)
        var coverage=[Int:[Int:Int]]()
        func samples(_ absent:Set<Int>,step:Int) throws -> (Int,Int,Int,Int) {
            var cells=[Piece.Depth:Int](),shaded=0
            let w=80/Double(step),h=60/Double(step)
            for row in 0..<(18*step) {
                try Task.checkCancellation()
                for col in 0..<(24*step) {
                    let point=Vec2((Double(col)+0.5)*w,(Double(row)+0.5)*h)
                    let seen=evaluate(point,offstage:absent).filter(readable)
                    if issuedInk==true,step==1,absent.isEmpty {
                        for hit in seen {
                            exposed[hit.plate]+=1
                            coverage[hit.plate,default:[:]][hit.contour,default:0]+=1
                        }
                    }
                    for depth in Set(seen.map({ plates[$0.plate].depth })) { cells[depth,default:0]+=1 }
                    if step==1,absent.isEmpty,let icon=seen.first(where:{ plates[$0.plate].name==landmark }) {
                        iconSamples+=1
                        iconContours.insert(icon.contour)
                        iconSwatches.insert(plates[icon.plate].ink[icon.contour].base)
                    }
                    if seen.contains(where:{ hit in
                        let ink=plates[hit.plate].ink[hit.contour]
                        return ink.end.map { delta(ink.base,$0)>=0.08 } ?? false
                    }) { shaded+=1 }
                }
            }
            let area=step*step
            return (cells[.far,default:0]/area,cells[.mid,default:0]/area,cells[.near,default:0]/area,shaded/area)
        }
        func exposure(_ absent:Set<Int>) throws -> (Int,Int,Int,Int) {
            let coarse=try samples(absent,step:1)
            let (f,m,n,s)=coarse
            // A near silhouette can cross only seven coarse cell centres
            // while occupying more than eight cells of actual screen area.
            // Check a near miss at the same subcell spacing used by long
            // landmarks. Recompute all depths and gradients in one exposure.
            if issuedInk==true {
                // Distinct layers and camera depth are author choices.
                // Reintegrate marginal value evidence, not a quota of
                // pixels reserved for a depth the artist did not request.
                guard (8..<12).contains(s) else { return coarse }
            } else {
                guard f>=18,m>=18,n>=4,s>=8,(f<24 || m<24 || n<8 || s<12) else { return coarse }
            }
            let integrated=try samples(absent,step:5)
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled {
                print("Online depth area · far mid near shaded · \(coarse) · 5x5 \(integrated)")
            }
            #endif
            return integrated
        }
        // Never pool visible cells from different instants. Require
        // contrast and coverage in a single exposure. The older format
        // promised a three-plane separation and keeps that check.
        func depthEvidence(_ far:Int,_ mid:Int,_ near:Int) -> Bool {
            issuedInk==true || (far>=24 && mid>=24 && near>=8)
        }
        var (far,mid,near,shadedSamples)=try exposure([])
        for absent in endpoints {
            if depthEvidence(far,mid,near),shadedSamples>=12 { break }
            let (a,b,c,s)=try exposure(absent)
            if depthEvidence(a,b,c),s>=12 { far=a;mid=b;near=c;shadedSamples=s }
        }
        // Report by the model's layer index, independent of the sorted
        // painter order. Visibility estimates are advice, never a ranking
        // that changes the artist's choice of subject.
        let cells=pieces.map { part -> Int in
            guard let slot=plates.firstIndex(where:{ $0.name==part.name }) else { return 0 }
            return exposed[slot]
        }
        #if ANIMUSE_FILM_HOST
        if issuedInk==true,GLM54LiveTest.enabled {
            let choice=pieces.first(where:{ $0.name==landmark })?.depth?.rawValue ?? ""
            print("Online directed depths · \(Set(sorted).count) planes · visible \(far)/\(mid)/\(near) · focal layer \(choice)")
        }
        #endif
        guard depthEvidence(far,mid,near) else {
            throw fail("实际可见远/中/近景格数 \(far)/\(mid)/\(near)，最少各 24/24/8 格。原图层下标顺序的中心取样可见格数为 \(cells)。请按画面实际空间关系调整景深、叠放或透明度，保留主景和焦点。",planes:true)
        }
        // A long rail can fall completely between the 60 px rows,
        // or occupy a whole row with a single thin edge. Reintegrate
        // shallow landmarks over 5 x 5 subcells in their actual bounds.
        // Keep the same area, contrast, colour and occlusion criteria.
        var unit=1
        // An artist can separate light and shadow with solid planes.
        // Only a substantial, exposed area on the actual focal plane can
        // substitute for a continuous ramp. Measure value through overdraw.
        var planes=[Int:(value:Double,count:Int)]()
        if let layer=plates.first(where:{ $0.name==landmark }),let first=layer.ink.first {
            let box=layer.ink.dropFirst().reduce(first.bounds) { $0.union($1.bounds) }
            func resample(offstage:Set<Int>) throws {
                unit=25
                iconSamples=0
                iconContours.removeAll()
                iconSwatches.removeAll()
                planes.removeAll()
                for y in stride(from:6,to:1080,by:12) where Double(y)>=box.minY && Double(y)<=box.maxY {
                    try Task.checkCancellation()
                    for x in stride(from:8,to:1920,by:16) where Double(x)>=box.minX && Double(x)<=box.maxX {
                        if let icon=evaluate(Vec2(Double(x),Double(y)),offstage:offstage).first(where:{ plates[$0.plate].name==landmark && readable($0) }) {
                            iconSamples+=1
                            iconContours.insert(icon.contour)
                            let ink=layer.ink[icon.contour]
                            iconSwatches.insert(ink.base)
                            if issuedInk==true,icon.weight>=0.60,ink.opacity>=0.7 {
                                let point=Vec2(Double(x),Double(y))
                                var paint=base
                                for plate in plates {
                                    guard let (_,c)=plate.hit(point) else { continue }
                                    let a=plate.opacity*c.a
                                    paint = .init(r:paint.r+(c.r-paint.r)*a,g:paint.g+(c.g-paint.g)*a,
                                                  b:paint.b+(c.b-paint.b)*a,a:1)
                                }
                                let luma=paint.r*0.2126+paint.g*0.7152+paint.b*0.0722
                                let old=planes[icon.contour] ?? (0.0,0)
                                planes[icon.contour]=(old.0+luma,old.1+1)
                            }
                        }
                    }
                }
            }
            let featured=pieces.first(where:{ $0.name==landmark })
            let subject=featured?.transit
            let fixture=featured?.lights?.first?.field
            // A lantern's tapered edge can miss several grid centres.
            // Count partial cells on the actual projection, including
            // occlusion, without changing its size or lowering the quota.
            let closeCall=(8...11).contains(iconSamples) && (fixture == .lantern || fixture == .dial)
            // A large water plane may only be visible in narrow bands
            // between the rail and the stone deck. The coarse grid can
            // miss every crest despite passing the area test.
            let sparse=box.width>=960 && (8...180).contains(iconSamples) &&
                (iconContours.count<3 || iconSwatches.count<2)
            let precise=issuedInk==true && (shadedSamples<12 || iconSamples<12 ||
                iconContours.count<3 || iconSwatches.count<2)
            if (box.width>=960 && box.width>=5*box.height) || subject?.kind == .tracks || closeCall || sparse || precise {
                #if ANIMUSE_FILM_HOST
                let coarse=iconSamples
                #endif
                try resample(offstage:[])
                #if ANIMUSE_FILM_HOST
                if sparse,GLM54LiveTest.enabled {
                    print("Online thin landmark · \(coarse) to \(Double(iconSamples)/Double(unit)) cells · \(iconContours.count) contours · \(iconSwatches.count) colours")
                }
                if closeCall,GLM54LiveTest.enabled {
                    print("Online fixture area · \(coarse) · integrated \(Double(iconSamples)/Double(unit))")
                }
                #endif
            }
            // A moving car can hide the whole platform at its stop.
            // Test a fixed landmark at the two actual journey endpoints
            // as well. Never remove parked cars, or combine a reveal at
            // one end with a reveal at the other to reach the minimum.
            if subject?.travel==nil {
                for absent in endpoints {
                    guard iconSamples<12*unit || iconContours.count<3 || iconSwatches.count<2 else { break }
                    try resample(offstage:absent)
                }
            }
        }
        var levelsSeen=[Double](),area=0
        let values=planes.values.compactMap { sample -> Double? in
            guard sample.count>=unit else { return nil }
            area+=sample.count
            return sample.value/Double(sample.count)
        }
        for level in values.sorted() {
            if let previous=levelsSeen.last,level-previous<0.072 { continue }
            levelsSeen.append(level)
        }
        let modeled=issuedInk==true && levelsSeen.count>=4 && area>=12*unit
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            if modeled { print("Online focal paint · \(levelsSeen.count) independent tonal planes · \(area/unit) visible cells") }
            print("Online landmark proof · \(Double(iconSamples)/Double(unit)) cells · \(iconContours.count) contours · \(iconSwatches.count) colours · \(shadedSamples) shaded")
        }
        #endif
        let projected=iconSamples>=12*unit && (issuedInk==true || iconSamples<=180*unit)
        guard projected,iconContours.count>=3,iconSwatches.count>=2,shadedSamples>=12 || modeled else {
            let visible=String(format:"%.1f",Double(iconSamples)/Double(unit))
            // Reordering cannot add pigments missing from sound
            // geometry. Offer only actually exposed, unlit paths and
            // leave all layers, camera targets and prior light intact.
            if issuedInk==true,projected,iconContours.count>=3,iconSwatches.count>=2,
               shadedSamples<12,!modeled {
                var choices=[String:Int]()
                for (n,hits) in coverage {
                    let plate=plates[n]
                    guard let i=pieces.firstIndex(where:{ $0.name==plate.name }),
                          pieces[i].paths.count==plate.ink.count else { continue }
                    let lit=Set((pieces[i].lights ?? []).map(\.path))
                    for (j,cells) in hits where !lit.contains(j) && plate.ink.indices.contains(j) {
                        guard plate.ink[j].end==nil else { continue }
                        choices["\(i)#\(j)"]=cells
                    }
                }
                if !choices.isEmpty,choices.values.reduce(0,+)+shadedSamples>=12 {
                    #if ANIMUSE_GLM_LIVE
                    print("Online set paint survey · \(choices.count) visible unlit paths · \(shadedSamples) shaded · \(levelsSeen.count) focal levels · geometry accepted")
                    #endif
                    let note="主景已有 \(visible) 格、\(iconContours.count) 个可见轮廓。景层和原画形状保持不变。渐变露出 \(shadedSamples) 格，需要 12 格，或主景亮度分成四档大面（目前 \(levelsSeen.count) 档）。请在现有笔画上补足画面明暗。"
                    throw DirectionFailure(note,redraw:.setPigment(choices))
                }
            }
            let feedback=issuedInk==true ? "。原图层下标顺序的中心取样可见格数 \(cells)。结合原文重选合适的主体或调整遮挡。保留其他层的景深分工与演员的承托面。" : ""
            let areaNote=issuedInk==true ? "主景至少在画面露出 12 格" : "中景标志在画面中须占 12–180 格"
            throw fail(areaNote+"并露出至少三块、两种明暗原色的画面形体，保留 12 格可见渐变或在主景绘出四档分明的明暗大面。当前约 \(visible) 格、\(iconContours.count) 块、\(iconSwatches.count) 色，渐变 \(shadedSamples) 格"+feedback,planes:true)
        }
        iconSamples=(iconSamples+unit/2)/unit
        // Sample the core itself after compositing. A visible halo at
        // the edges of a roof is insufficient evidence of a clear light.
        for piece in pieces where piece.lights?.first?.field == .beacon {
            guard let i=plates.firstIndex(where:{ $0.name==piece.name }),let core=plates[i].ink.last,
                  piece.name != landmark,piece.depth != .near,plates[i].ink.count==5,
                  (7.9...24.1).contains(core.bounds.width),(7.9...24.1).contains(core.bounds.height),
                  (piece.opacity ?? 100)==100,piece.lights?.first?.path==0 else {
                throw fail("远灯 beacon 要用独立的远景或中景层，另选中景地标")
            }
            let c=core.bounds.center,r=core.bounds.width*0.25
            let away=absentAtBeacon(piece)
            let offstage=Set(plates.indices.filter { away.contains(plates[$0].name) })
            for point in [c,c+Vec2(r,0),c-Vec2(r,0),c+Vec2(0,r),c-Vec2(0,r)] {
                guard (0...1920).contains(point.x),(0...1080).contains(point.y),
                      evaluate(point,offstage:offstage).contains(where:{ $0.plate==i && $0.contour==4 && $0.weight>=0.65 }) else {
                    throw fail("远灯 beacon 被遮住。若原文没有这盏远灯，请直接省略它和相应的 watch。若必须保留，避开车身和建筑，放在远山之后可见的空处。")
                }
            }
        }
        // A trace can fall entirely between the coarse scenery probes.
        // Inspect its own stroke after all other set pieces are painted.
        for piece in pieces where piece.surface != nil {
            guard let slot=plates.firstIndex(where:{ $0.name==piece.name }),
                  let stroke=plates[slot].ink.first else { throw fail("材质细节缺失") }
            let box=stroke.bounds
            var samples=0,visible=0
            for y in 0..<17 {
                try Task.checkCancellation()
                for x in 0..<29 {
                    let q=Vec2(box.minX+box.width*(Double(x)+0.5)/29,box.minY+box.height*(Double(y)+0.5)/17)
                    guard stroke.contains(q) else { continue }
                    samples+=1
                    if evaluate(q).contains(where:{ $0.plate==slot && $0.weight>=0.65 }) { visible+=1 }
                }
            }
            guard samples>=8,visible*10>=samples*9 else { throw fail("材质细节被遮挡，请让 mark.x 避开建筑、近景和钟灯") }
        }
        // The support and housing can pass coarse coverage even when the
        // viewer cannot read the hands. Sample inside the minute track.
        if let item=pieces.first(where:{ $0.name==landmark }),
           let dial=item.lights?.first(where:{ $0.field == .dial }),
           let index=plates.firstIndex(where:{ $0.name==landmark }) {
            let ink=plates[index].ink
            guard ink.indices.contains(dial.path) else { throw fail("主钟缺少表盘") }
            let box=ink[dial.path].bounds
            func exposed(_ point:Vec2) -> Bool {
                evaluate(point).contains { $0.plate==index && $0.weight>=0.65 }
            }
            var readableHours=0
            for hour in 0..<12 {
                let a=Double(hour)*Double.pi/6
                if exposed(box.center+Vec2(cos(a)*box.width*0.43,sin(a)*box.height*0.43)) { readableHours+=1 }
            }
            guard exposed(box.center),readableHours>=11 else { throw fail("主钟的表盘被遮住，给指针和刻度留出可见空间") }
        }
        // A light can be legible across the scene while its source
        // disappears behind the eave. Require the actual solid panes,
        // in addition to the same coverage test as any other landmark.
        if let item=pieces.first(where:{ $0.name==landmark }),
           let aura=item.lights?.first,aura.field == .lantern,
           let glass=item.lights?.first(where:{ $0.field == .glass }),
           let index=plates.firstIndex(where:{ $0.name==landmark }) {
            let ink=plates[index].ink
            guard ink.indices.contains(glass.path) else { throw fail("主灯缺少玻璃面") }
            let box=ink[glass.path].bounds
            var visible=0
            for i in -2...2 {
                for j in -2...2 {
                    let p=box.center+Vec2(Double(i)*box.width/6,Double(j)*box.height/6)
                    let seen=evaluate(p)
                    if seen.contains(where:{ $0.plate==index && $0.contour != aura.path && $0.weight>=0.65 }) {
                        visible+=1
                    }
                }
            }
            guard visible>=15 else {
                throw fail("主灯玻璃被遮住，给灯身留出可见空间，移开屋檐或遮挡物")
            }
        }
        let probes=ground.isEmpty ? Set(marks).sorted().map { FootProbe(tenths:$0*192,y:nil) } : ground
        var unpainted=[FootProbe](),occluded=false
        #if ANIMUSE_GLM_LIVE
        var shared=0
        #endif
        for probe in probes {
            try Task.checkCancellation()
            let mark=probe.x
            let ys=probe.y.map { [Double($0)] } ?? [846.0,876.0,906.0]
            let supported=ys.contains { y in
                let point=Vec2(mark,y)
                guard let visible=supportHit(at:point,plates:plates,base:base),readable(visible) else { return false }
                #if ANIMUSE_GLM_LIVE
                if !evaluate(point).contains(where:{ $0.plate==visible.plate && readable($0) }) {
                    // Verify the counterfactual with the independent reverse
                    // alpha expansion used by the Linux live harness.
                    var channels=[Double]()
                    for drop in [false,true] {
                        var light=Vec2.zero,blue=0.0,remaining=1.0
                        for layer in plates.reversed() {
                            if drop && !layer.foreground && layer.depth != .far { continue }
                            guard let (_,c)=layer.hit(point) else { continue }
                            let weight=remaining*layer.opacity*c.a
                            light=light+Vec2(c.r,c.g)*weight
                            blue+=c.b*weight
                            remaining-=weight
                        }
                        channels+=[light.x+base.r*remaining,light.y+base.g*remaining,blue+base.b*remaining]
                    }
                    let range=(0..<3).map { abs(channels[$0]-channels[$0+3]) }.max() ?? 0
                    guard abs(visible.delta-range)<1e-8,range>=0.045,visible.weight>=0.20 else { return false }
                    shared+=1
                }
                #endif
                return true
            }
            if !supported {
                unpainted.append(probe)
                if plates.contains(where:{ p in ys.contains(where:{ p.hit(Vec2(mark,$0)) != nil }) }) {
                    occluded=true
                }
            }
        }
        #if ANIMUSE_GLM_LIVE
        if shared>0 { print("Online joint ground coverage · \(shared) marks · full paint stack verified front to back") }
        #endif
        if !unpainted.isEmpty {
            let coordinates=unpainted.map(\.label).joined(separator:" ")
            let note="人物站位下缺少可见承托面。\(coordinates) 处需要实际可见的笔迹，与下层区分，且不能被前景挡住。"
            if issuedInk==true {
                let report=try supportReport(unpainted,plates:plates)
                func measured(_ fault:DirectionFailure) -> DirectionFailure {
                    var result=fault
                    result.lostFloor=report
                    return result
                }
                if repairLayers.isEmpty { throw measured(fail(note,planes:occluded)) }
                guard !report.layers.isEmpty else {
                    // Appending paint below an opaque occluder cannot
                    // work, even after repeated calls. Request a revision
                    // to the model's plane choices first.
                    let clue=String(report.evidence.prefix(800))
                    throw measured(DirectionFailure(note+"暂无单层能露出所有站位。请核对遮挡层、前景标记与透明度。以下为层号#笔号@不透明度，从前往后。\n"+clue,redraw:.planes))
                }
                throw measured(DirectionFailure(note,redraw:.surfacePaint(report)))
            }
            throw fail(note,planes:occluded)
        }
        for probe in probes {
            try Task.checkCancellation()
            let mark=probe.x
            let top=probe.y.map { Double($0-520) } ?? 310.0
            // Broad hollow plates have visible paint on both sides of the
            // actor. Probe the entire corridor, accounting for actual holes
            // and group opacity. Keep the original checks on legacy sets.
            if issuedInk==true,plates.contains(where:{ $0.foreground }) {
                for sample in 0..<(probe.y == nil ? 25 : 26) {
                    let y=top+Double(sample)*20.0
                    var covered=0.0
                    for column in -4...4 {
                        let point=Vec2(mark+Double(column)*15,y)
                        let amount=evaluate(point).reduce(0.0) { total,hit in
                            total+(plates[hit.plate].foreground ? hit.weight : 0)
                        }
                        covered+=amount
                        if amount>=0.28 && abs(column)<=1 {
                            throw fail("近景遮住人物站位 \(probe.label) 的表演中心，请在可见色层留出实际开口。",planes:true)
                        }
                    }
                    if covered>2.7 { throw fail("近景在人物 \(probe.label) 站位遮挡过多，请保留通透的表演区域。",planes:true) }
                }
                continue
            }
            for dx in [-42.0,0.0,42.0] {
                for offset in [0.0,120.0,240.0,360.0,480.0] {
                    let y=top+offset
                    guard !evaluate(Vec2(mark+dx,y)).contains(where:{ plates[$0.plate].foreground && $0.weight>=0.28 }) else {
                        throw fail("实际近景在人物 \(probe.label) 站位遮住表演区域；移到边缘、低处或开出真实透明孔")
                    }
                }
            }
        }
        return .init(far:far,mid:mid,near:near,landmark:iconSamples,markCount:probes.count)
    }
}

// A model that wrapped every layer in a list of its own, wrote each contour as
// an object, or left a field out, has still drawn the same scene. The scene's
// cleanup judges what was drawn. On 2026-12-19 two of eight scene answers in a
// row did one or the other, and each cost a second request.
extension DirectorScenery {
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        let base=try box.decode(String.self,forKey:.background)
        background=decoder.userInfo[DirectorInk.key] != nil && base.hasPrefix("#") ? String(base.dropFirst()) : base
        if decoder.userInfo[DirectorInk.key] != nil { issuedInk=true }
        else { issuedInk=try box.decodeIfPresent(Bool.self,forKey:.issuedInk) }
        if issuedInk != true,let painted=try DirectorSetDrawing.expand(decoder) {
            pieces=painted.pieces
            landmark=painted.landmark
            nightAir=painted.nightAir
            return
        }
        if let air=try box.decodeIfPresent(String.self,forKey:.nightAir),
           air.count==7,air.first=="#",DirectorCelPaint.rgb(air) != nil { nightAir=air }
        if decoder.userInfo[DirectorInk.key] != nil {
            landmark=try box.decodeIfPresent(String.self,forKey:.landmark) ?? (decoder.userInfo[DirectorInk.subject] as? String)
            pieces=try box.decode([Piece].self,forKey:.pieces)
            return
        }
        landmark = try? box.decode(String.self,forKey:.landmark)
        if let flat = try? box.decode([Piece].self, forKey: .pieces) { pieces = flat }
        else { pieces = try box.decode([[Piece]].self, forKey: .pieces).flatMap { $0 } }
    }
}

extension DirectorScenery.Piece.Light {
    init(from decoder:Decoder) throws {
        let box=try decoder.container(keyedBy:CodingKeys.self)
        path=try box.decode(Int.self,forKey:.path)
        to=try box.decode(String.self,forKey:.to)
        field=try box.decodeIfPresent(Field.self,forKey:.field)
        axis=try box.decodeIfPresent([Int].self,forKey:.axis)
        radial=try box.decodeIfPresent([Int].self,forKey:.radial)
        ramp=try box.decodeIfPresent([DirectorFinish.Wash.ColourKey].self,forKey:.ramp)
        alpha=try box.decodeIfPresent(Int.self,forKey:.alpha)
        end=try box.decodeIfPresent(Int.self,forKey:.end)
        // Only an independently specified geometry has no angle. Keep
        // the existing on-disk marker, which pigment() maps to nil.
        // An explicit, conflicting angle still goes through validation.
        if !box.contains(.angle),field==nil,(axis != nil) != (radial != nil) {
            angle=0
        } else {
            angle=try box.decode(Int.self,forKey:.angle)
        }
    }
}

extension DirectorScenery.Piece {
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        inserts=try box.decodeIfPresent([[Int]].self,forKey:.inserts)
        gaze=try box.decodeIfPresent([[Int]].self,forKey:.gaze)
        washes=try box.decodeIfPresent([DirectorFinish.Band].self,forKey:.washes)
        attachment=try box.decodeIfPresent(DirectorInk.Attachment.self,forKey:.attachment)
        if let ink=decoder.userInfo[DirectorInk.key] as? DirectorInk {
            name=try box.decode(String.self,forKey:.name)
            movement=try box.decodeIfPresent(DirectorInk.Movement.self,forKey:.movement)
            let raw=try box.decode([String].self,forKey:.paths)
            if decoder.userInfo[DirectorInk.allowRedraw] as? Bool==true {
                let sheet=DirectorInk.Held.examine(raw)
                paths=sheet.paths
                held=sheet.held
            } else { paths=try ink.layer(raw) }
            lights=try box.decodeIfPresent([Light].self,forKey:.lights)?.map {
                var item=$0
                if item.to.hasPrefix("#") { item.to=String(item.to.dropFirst()) }
                return item
            }
            depth=try box.decodeIfPresent(Depth.self,forKey:.depth)
            opacity=try box.decodeIfPresent(Int.self,forKey:.opacity)
            foreground=try box.decodeIfPresent(Bool.self,forKey:.foreground)
            cutouts=try box.decodeIfPresent([String].self,forKey:.cutouts)?.map(ink.compile)
            return
        }
        name = (try? box.decode(String.self, forKey: .name)) ?? ""
        // Keep unreadable slots until cleanup remaps the lights' source indices.
        paths = (try? box.decode([Contour].self, forKey: .paths))?.map { $0.string ?? "" } ?? []
        foreground = try? box.decode(Bool.self, forKey: .foreground)
        lights = try? box.decode([Light].self, forKey: .lights)
        cutouts = (try? box.decode([Contour].self,forKey:.cutouts))?.map { $0.string ?? "" }
        opacity = try? box.decode(Int.self,forKey:.opacity)
        depth = try? box.decode(Depth.self,forKey:.depth)
        movement=try box.decodeIfPresent(DirectorInk.Movement.self,forKey:.movement)
        motion = try? box.decode(Motion.self,forKey:.motion)
        transit = try box.decodeIfPresent(Transit.self,forKey:.transit)
        pavingWetness = try? box.decode(Int.self,forKey:.pavingWetness)
        lampOn = try box.decodeIfPresent(Int.self,forKey:.lampOn)
        building = try box.decodeIfPresent(Building.self,forKey:.building)
        watch = try box.decodeIfPresent([Int].self,forKey:.watch)
        ticks = try box.decodeIfPresent([Tick].self,forKey:.ticks)
        surface = try box.decodeIfPresent(Surface.self,forKey:.surface)
    }
}


/// A separately commissioned prop, not a lookup into the stock art library.
/// Closed contours remain native vector paths and use the existing contact solver.
struct DirectorPropDrawing: Codable, Sendable {
    var paths: [String]
    var casework:Casework? = nil
    var lid:Lid? = nil
    // [first palm x,y, second palm x,y, longest stage dimension].
    // The contacts are in the same drawing coordinates as the paths.
    var grips:[Int]? = nil
    // Local palm contact, projected longest dimension and starting
    // clockwise angle. The local contact becomes the rotation pivot.
    var grasp:[Int]? = nil
    var contact:[[Int]]? = nil
    struct Exposure:Codable,Sendable,Equatable {
        let depth:String
        let shots:[Int]
        var conceal:Bool? = nil
        // Centre of the painted bounds at the first contact sample.
        // The pending flag lives only in a temporary measurement build.
        var center:[Int]? = nil
        var awaitingCenter=false
        private enum CodingKeys:String,CodingKey,CaseIterable { case depth,shots,conceal,center }
        static let reviewFields=Set(CodingKeys.allCases.map(\.rawValue))

        func interval(_ name:String,_ board:DirectorBoard) throws -> ClosedRange<Int> {
            let holds=board.shots.indices.filter { board.shots[$0].prop==name }
            guard ["front","behind"].contains(depth),shots.count==2,
                  let a=holds.first,let b=holds.last,
                  shots[0]>=1,shots[0]<=a+1,shots[1]>=b+1,shots[1]<=board.shots.count,
                  depth=="front" || conceal != true else {
                throw DirectionFailure("exposure.depth 用 front 或 behind。shots 是从 1 开始、覆盖全部引用和共同接触镜头的首尾镜号。仅刻意前景遮脸可写 conceal 为 true。")
            }
            let span=(shots[0]-1)...(shots[1]-1)
            var place=board.setting
            var locations=Set<String>()
            for i in board.shots.indices {
                if let next=board.shots[i].location { place=next }
                if span.contains(i) { locations.insert(place) }
            }
            guard locations.count==1 else { throw DirectionFailure("同一道具的连续曝光不能跨场。请缩小 exposure.shots。") }
            return span
        }
    }
    var exposure:Exposure? = nil
    // Archival product of a verified finish. Raw prop commands cannot
    // supply this field, and it never implies a subject or a contour.
    var washes:[DirectorFinish.Band]? = nil

    /// One piece of art for an object already in the actor's hand.
    /// Colour and construction belong to the prop. Motion belongs to
    /// the approved shots, so an archived drawing can be used again.
    struct Casework:Codable,Sendable {
        enum Form:String,Codable,Sendable { case circle,oval,cushion }
        enum Pin:String,Codable,Sendable { case top,left,right }
        enum Motif:String,Codable,Sendable { case plain,leaf,flower,star,moon,heart,wave }
        let form:Form
        let hinge:Pin
        let metal,cover,lining,accent:String
        let motif:Motif
        // A watch face is a separate material from the case lining.
        // Earlier drafts used the lining for both.
        var dial:String?
        var handInk:String?
        var minute:Int?
        var petals:Int?
        var breadth:Int?

        struct Plates {
            let art:VectorArt
            let hinge,normal:Vec2
            let thickness:Double
            let inner,outer,wall:Range<Int>
            let body:Int
            let hands:[Int]
        }

        // Circular and cushion-shaped cases share four sections. Vary
        // the shoulder of the silhouette instead of scaling an emblem.
        private func rim(_ x:Double,_ y:Double,at p:Vec2 = .zero,round:Bool=false) -> [PathCommand] {
            let c=round || form != .cushion ? 0.55228475 : 0.85
            func q(_ u:Double,_ v:Double) -> Vec2 { p+Vec2(x*u,y*v) }
            return [.move(q(0,-1)),.cubic(c1:q(c,-1),c2:q(1,-c),to:q(1,0)),
                    .cubic(c1:q(1,c),c2:q(c,1),to:q(0,1)),.cubic(c1:q(-c,1),c2:q(-1,c),to:q(-1,0)),
                    .cubic(c1:q(-1,-c),c2:q(-c,-1),to:q(0,-1)),.close]
        }

        func plates() throws -> Plates {
            let pigments=[metal,cover,lining,accent]+[dial,handInk].compactMap { $0 }
            guard pigments.allSatisfy({ DirectorCelPaint.rgb($0) != nil }),
                  minute != nil || (dial==nil && handInk==nil),
                  (0...719).contains(minute ?? 0),(-10...10).contains(breadth ?? 0),
                  (4...10).contains(petals ?? 6) else {
                throw DirectionFailure("开合道具需六位 RGB 色、0–719 的表盘分钟数、4–10 瓣及 -10 至 10 的宽度。")
            }
            func hex(_ value:String) -> String {
                value.hasPrefix("#") ? value.uppercased() : "#"+value.uppercased()
            }
            let alloy=hex(metal),enamel=hex(cover),bed=hex(dial ?? lining),inlay=hex(accent)
            let mix=HexColor.mix
            let ink=mix(alloy,"#171322",0.86),bronze=mix(alloy,ink,0.54)
            let light=mix(alloy,"#FFF6D8",0.72),flash=mix(light,"#FFFFFF",0.6)
            let polish=Gradient.ramp([(0,bronze),(0.15,alloy),(0.27,flash),(0.30,light),
                    (0.55,alloy),(0.69,bronze),(0.91,light),(1,alloy)],from:Vec2(0,0),to:Vec2(0.92,1))
            let w=(form == .oval ? 82.0 : form == .cushion ? 116.0 : 100.0)+Double(breadth ?? 0)*1.3
            let h=form == .cushion ? 87.0 : 100.0
            let axis:Vec2
            switch hinge {
            case .top: axis=Vec2(0,1)
            case .left: axis=Vec2(1,0)
            case .right: axis=Vec2(-1,0)
            }
            let pin = -axis*(hinge == .top ? h : w)
            let tangent=axis.perpendicular
            var shapes=[VectorShape]()
            func add(_ c:String,_ path:[PathCommand],_ gradient:Gradient?=nil) {
                shapes.append(.init(fillHex:c,commands:path,gradient:gradient))
            }
            func polygon(_ paint:String,_ points:[Vec2],_ gradient:Gradient?=nil) {
                guard let a=points.first else { return }
                add(paint,[.move(a)]+points.dropFirst().map(PathCommand.line)+[.close],gradient)
            }
            func disc(_ c:String,_ radius:Double,_ p:Vec2 = .zero) {
                add(c,rim(radius,radius,at:p,round:true))
            }
            func pinStrip(_ color:String,_ a:Double,_ b:Double,_ y:Double,_ z:Double,_ gradient:Gradient?=nil) {
                func q(_ u:Double,_ v:Double) -> Vec2 { pin+tangent*u+axis*v }
                polygon(color,[q(a,y),q(b,y),q(b,z),q(a,z)],gradient)
            }
            let body=shapes.count
            add(ink,rim(w+3,h+4,at:Vec2(0,3)))
            add(bronze,rim(w+1,h+2,at:Vec2(0,3)),polish)
            add(ink,rim(w,h))
            add(alloy,rim(w-3,h-3),polish)
            add(ink,rim(w-10,h-10))
            add(mix(bed,ink,0.48),rim(w-12,h-12))
            let paper=Gradient.ramp([(0,mix(bed,light,0.25)),(0.72,bed),(1,mix(bed,ink,0.19))],
                                    from:Vec2(0.41,0.39),to:Vec2(0.41,0.39),radius:0.67)
            add(bed,rim(w-14,h-15,at:Vec2(0,1)),paper)
            let r=min(w,h)-17
            let mark=mix(inlay,ink,0.46)
            func emblem(_ scale:Double,at centre:Vec2 = .zero) {
                func q(_ x:Double,_ y:Double) -> Vec2 { centre+Vec2(x*scale,y*scale) }
                switch motif {
                case .plain: return
                case .moon:
                    add(inlay,[.move(q(0.36,-0.88)),.cubic(c1:q(-1.25,-0.88),c2:q(-1.1,1.42),to:q(0.53,0.71)),
                               .quad(control:q(-0.39,0.09),to:q(0.36,-0.88)),.close])
                case .star:
                    polygon(inlay,(0..<10).map { i in
                        let radius:Double=i.isMultiple(of:2) ? scale : scale*0.42
                        return centre+Vec2(0,-radius).rotated(by:Double(i)*Double.pi/5)
                    })
                case .heart:
                    add(inlay,[.move(q(0,0.89)),.cubic(c1:q(-1.81,-0.41),c2:q(-0.44,-1.22),to:q(0,-0.51)),
                               .cubic(c1:q(0.44,-1.22),c2:q(1.81,-0.41),to:q(0,0.89)),.close])
                case .wave:
                    for i in -1...1 {
                        let y=Double(i)*0.4
                        add(i==0 ? inlay : mark,[.move(q(-0.88,y)),.cubic(c1:q(-0.42,y-0.68),c2:q(0.12,y+0.28),to:q(0.88,y-0.08)),
                            .cubic(c1:q(0.12,y+0.58),c2:q(-0.4,y-0.37),to:q(-0.88,y)),.close])
                    }
                case .leaf:
                    add(mark,[.move(q(-0.61,0.68)),.quad(control:q(-1,-0.65),to:q(0.75,-0.84)),
                              .quad(control:q(0.72,0.78),to:q(-0.61,0.68)),.close])
                    add(inlay,[.move(q(-0.61,0.68)),.quad(control:q(-0.86,-0.56),to:q(0.69,-0.8)),
                               .quad(control:q(-0.29,-0.1),to:q(-0.61,0.68)),.close])
                    polygon(light,[q(-0.84,0.9),q(-0.05,-0.12),q(0.23,-0.27),q(-0.72,0.9)])
                case .flower:
                    let n=petals ?? 6
                    for i in 0..<n {
                        let theta=(Double(i)+0.17)*2*Double.pi/Double(n)
                        func a(_ x:Double,_ y:Double) -> Vec2 {
                            let u=x*scale*6/Double(n)
                            return centre+Vec2(u,y*scale).rotated(by:theta)
                        }
                        let c=i.isMultiple(of:2) ? inlay : mix(inlay,ink,0.14)
                        add(c,[.move(centre),.cubic(c1:a(-0.38,-0.44),c2:a(-0.37,-1.12),to:a(-0.03,-0.87)),
                               .cubic(c1:a(0.23,-1.14),c2:a(0.46,-0.61),to:centre),.close])
                        add(mix(c,flash,0.53),[.move(a(0,-0.1)),.quad(control:a(-0.25,-0.48),to:a(-0.05,-0.74)),
                            .quad(control:a(-0.08,-0.45),to:a(0,-0.1)),.close])
                    }
                    disc(mark,scale*0.21,centre)
                    disc(light,scale*0.17,q(-0.02,-0.03))
                }
            }
            var hands=[Int]()
            if let minute {
                guard let channels=DirectorCelPaint.rgb(bed) else { throw DirectionFailure("表盘需使用六位 RGB 色。") }
                let value:Int=channels[0]+channels[1]*2+channels[2]
                let dark=value<440
                let lines=handInk.map(hex) ?? (dark ? flash : ink)
                if let colour=DirectorCelPaint.rgb(lines),handInk != nil {
                    let difference=abs(value-(colour[0]+colour[1]*2+colour[2]))
                    guard difference>=240 else {
                        throw DirectionFailure("请拉开表针 handInk 与表盘 dial 的明度差，同时保留故事给出的材质。")
                    }
                }
                add(alloy,rim(r*0.82,r*0.82,round:true),polish)
                add(bed,rim(r*0.79,r*0.79,round:true),paper)
                // Keep the chosen maker's mark out of the pivot and the
                // time display. Use the free quadrant farthest from the
                // two hands, so it cannot read as a third hand.
                let hour=Double(minute)*Double.pi/360
                let minuteAngle=Double(minute%60)*Double.pi/30
                let short=Vec2(0,-1).rotated(by:hour)
                let long=Vec2(0,-1).rotated(by:minuteAngle)
                let options=[Vec2(0,-1),Vec2(0,1),Vec2(-1,0),Vec2(1,0)]
                var spot=options[0],best=2.0
                for axis in options {
                    let score=max(axis.dot(short),axis.dot(long))
                    if score<best { spot=axis;best=score }
                }
                emblem(r*0.119,at:spot*(r*0.49))
                for i in 0..<60 {
                    let heavy=i.isMultiple(of:5)
                    let angle=Double(i)*Double.pi/30
                    let axis=Vec2(0,-r).rotated(by:angle),side=axis.perpendicular*(heavy ? 0.027 : 0.008)
                    let a=axis*(heavy ? 0.805 : 0.906),b=axis*0.966
                    polygon(heavy ? lines : bronze,[a-side,b-side,b+side,a+side])
                }
                for (axis,span) in [(short,0.56),(long,0.77)] {
                    let a=axis*r
                    let s=a.perpendicular*(span>0.6 ? 0.027 : 0.044)
                    hands.append(shapes.count)
                    polygon(lines,[a*span,a*0.25+s,-a*0.17,a*0.25-s])
                }
                disc(lines,6)
                disc(alloy,3)
            } else { emblem(r*0.83) }

            // A finite wall crosses the silhouette as the cover goes
            // edge-on. The two painted faces share the hinge line.
            let wall=shapes.count
            add(ink,rim(w,h))
            let inside=shapes.count
            add(ink,rim(w,h))
            add(alloy,rim(w-2,h-2),polish)
            add(bronze,rim(w-9,h-9))
            add(light,rim(w-12,h-12),polish)
            let interior=dial==nil ? alloy : hex(lining)
            add(interior,rim(w-16,h-16),.ramp([(0,mix(bronze,enamel,0.22)),(0.72,interior),(1,light)]))
            let outside=shapes.count
            add(ink,rim(w,h))
            add(alloy,rim(w-2,h-2),polish)
            add(bronze,rim(w-9,h-9))
            // Two connected planes in the enamel, under one reflected
            // band. Use the actual cover colour to preserve model identity.
            let shadow=mix(enamel,ink,0.51),high=mix(enamel,flash,0.37)
            add(shadow,rim(w-12,h-12))
            let a=w-13,b=h-13
            add(high,[.move(Vec2(-a,0)),.cubic(c1:Vec2(-a,-b*0.55),c2:Vec2(-a*0.55,-b),to:Vec2(0,-b)),
                .cubic(c1:Vec2(a*0.53,-b),c2:Vec2(a*0.96,-b*0.59),to:Vec2(a*0.99,-b*0.15)),
                .cubic(c1:Vec2(a*0.32,-b*0.38),c2:Vec2(-a*0.36,b*0.61),to:Vec2(-a,0)),.close],
                .ramp([(0,high),(0.69,enamel),(1,mix(enamel,shadow,0.34))]))
            add(light,[.move(Vec2(-a*0.9,-b*0.26)),.quad(control:Vec2(-a*0.65,-b),to:Vec2(a*0.06,-b*0.89)),
                       .quad(control:Vec2(-a*0.57,-b*0.83),to:Vec2(-a*0.9,-b*0.26)),.close])
            let top=shapes.count
            pinStrip(ink,-26,26,-6,8)
            for i in [-1,0,1] {
                let x=Double(i)*16
                pinStrip(alloy,x-7,x+7,-4,6,polish)
                pinStrip(flash,x-7,x+7,-2,-1)
            }
            return Plates(art:.init(shapes:shapes),hinge:pin,normal:axis,thickness:5,
                          inner:inside..<outside,outer:outside..<top,wall:wall..<inside,body:body,hands:hands)
        }
    }

    /// A shared rigid body's translation is commissioned with its two
    /// binding points. The engine supplies no direction, distance or beat.
    struct Support {
        let poses:[(at:Double,offset:Vec2)]
        var start:Double { poses[0].at }
        var stop:Double { poses[poses.count-1].at }
        var rises:Bool { zip(poses,poses.dropFirst()).contains { $0.offset.y>$1.offset.y } }
        var slides:Bool { poses.contains { abs($0.offset.x-poses[0].offset.x)>=1 } }

        let firstCenter:Vec2?
        let needsPlacement:Bool
        let palmAngles:[Int]?
        let elbowSides:[Int]?
        init(_ keys:[[Int]]?,palms:Bool=false,exposure:Exposure?=nil,palmAngles:[Int]?=nil,segments:Int=1,
             meeting:[Int]?=nil,elbowSides:[Int]?=nil) throws {
            if let sides=elbowSides {
                guard meeting != nil,sides.count==2,sides.allSatisfy({ $0 == -1 || $0 == 1 }) else {
                    throw DirectionFailure("elbowSides 必须按角色顺序指定两项弯向，每项只能是 -1 或 1。")
                }
            }
            self.elbowSides=elbowSides
            if let pair=palmAngles {
                guard pair.count==2,pair.allSatisfy({ (-180...180).contains($0) }) else {
                    throw DirectionFailure("两手接触需要两项有效掌向。")
                }
            }
            self.palmAngles=palmAngles
            guard meeting==nil || (palms && exposure==nil) else { throw DirectorInk.required }
            needsPlacement=exposure?.awaitingCenter==true
            if let pair=meeting ?? exposure?.center {
                guard pair.count==2,(0...1920).contains(pair[0]),(0...1080).contains(pair[1]) else {
                    if palms { throw DirectionFailure("双方第一次接触的 center 需要 1920×1080 舞台内的两个整数坐标。") }
                    throw DirectionFailure("exposure.center 需要 1920×1080 舞台内的两个整数坐标。")
                }
                firstCenter=Vec2(Double(pair[0]),Double(pair[1]))
            } else { firstCenter=nil }
            guard (1...24).contains(segments) else { throw DirectorInk.required }
            if segments>1 {
                let length=segments*100
                guard !palms,let keys,(2...min(96,9*segments)).contains(keys.count),
                      keys.allSatisfy({ $0.count==3 && (0...length).contains($0[0]) &&
                          (-120...120).contains($0[1]) && (-120...120).contains($0[2]) }),
                      let a=keys.first,let b=keys.last,a[0]<100,b[0]>length-100,
                      zip(keys,keys.dropFirst()).allSatisfy({ $1[0]-$0[0]>=2 }) else {
                    throw DirectionFailure("连续 \(segments) 镜的 contact 在同一条时间轴上。每镜占 100，首键 0…99，末键 \(length-99)…\(length)，相邻至少 2。用 2…\(min(96,9*segments)) 行 [时间,dx,dy] 整数，两轴 ±120 像素。")
                }
                poses=keys.map { (Double($0[0])/Double(length),Vec2(Double($0[1]),Double($0[2]))) }
                return
            }
            let invalid=palms
                ? DirectionFailure("palmPath 需要 2–9 行 [百分比,dx,dy] 整数。时间在 8…92 之间且相邻至少 4%，保持接触到镜头末尾时最后一行可用 100。两轴位移在 ±120 像素以内。")
                : DirectionFailure("contact 需要 2–9 行 [百分比,dx,dy] 整数，首行时间 15…35，末行时间 65…85 或 100，相邻至少 4%，位移分别在 ±120 像素以内。")
            guard let keys,(2...9).contains(keys.count),
                  keys.allSatisfy({ $0.count==3 && (0...100).contains($0[0]) &&
                      (-120...120).contains($0[1]) && (-120...120).contains($0[2]) }),
                  let a=keys.first,let b=keys.last,
                  (palms ? (8...92) : (15...35)).contains(a[0]),
                  (palms ? (8...92) : (65...85)).contains(b[0]) || b[0]==100,
                  !palms || keys.dropLast().allSatisfy({ $0[0]<=92 }),
                  zip(keys,keys.dropFirst()).allSatisfy({ $1[0]-$0[0]>=4 }) else { throw invalid }
            poses=keys.map { (Double($0[0])/100,Vec2(Double($0[1]),Double($0[2]))) }
        }

        private func smooth(_ x:Double) -> Double {
            let t=max(0,min(1,x))
            return t*t*(3-2*t)
        }
        func amount(_ u:Double) -> Double {
            if u<start { return smooth(u/start) }
            if u>stop,stop<1 { return smooth((1-u)/(1-stop)) }
            return 1
        }
        func offset(_ u:Double) -> Vec2 {
            for (a,b) in zip(poses,poses.dropFirst()) where u<=b.at {
                return a.offset.lerp(b.offset,smooth((u-a.at)/(b.at-a.at)))
            }
            return poses[poses.count-1].offset
        }

        // The first pose is a stage coordinate. Evaluate every
        // endpoint and the nearest point on every intervening segment.
        // Monotone temporal easing does not change the reached region.
        func fits(_ first:Vec2,arm:Vec2,inner:Double,outer:Double) -> Bool {
            let rest=first-poses[0].offset-arm
            let low=inner*inner,high=outer*outer
            var previous:Vec2?
            for key in poses {
                let d=rest+key.offset
                guard d.dot(d)<=high && d.dot(d)>=low else { return false }
                if let p=previous {
                    let v=d-p
                    let t=max(0,min(1,-p.dot(v)/max(v.dot(v),1e-12)))
                    let nearest=p+v*t
                    if nearest.dot(nearest)<low { return false }
                }
                previous=d
            }
            return true
        }

        // Translate the entire submitted path into both two-link reach
        // annuli. An extremum of distance on each straight leg is at a
        // vertex or the orthogonal projection onto that leg. Easing never
        // changes the segment. No key may be clipped, moved or shortened.
        func origin(_ a:Vec2,_ b:Vec2,innerA:Double,outerA:Double,
                    innerB:Double,outerB:Double) -> Vec2? {
            let arms=[(a,innerA,outerA),(b,innerB,outerB)]
            guard arms.allSatisfy({ $0.1>=0 && $0.2>$0.1+0.01 }) else { return nil }
            guard !needsPlacement else { return nil }
            if let firstCenter {
                guard fits(firstCenter,arm:a,inner:innerA,outer:outerA),
                      fits(firstCenter,arm:b,inner:innerB,outer:outerB) else { return nil }
                return firstCenter-poses[0].offset
            }
            // Historical projects, reach-band probes, and non-object
            // palm contacts use the old relative coordinate system.
            let middle=(a+b)*0.5
            let direction=(b-a).normalized.perpendicular
            let allowance=min(outerA,outerB)*0.25
            // Alternate projections, with a bounded number of starts
            // for the two possible sides of an interior exclusion disc.
            for seed in [middle,middle+direction*allowance,middle-direction*allowance] {
                var center=seed
                for _ in 0..<48 {
                    var needsCorrection=false
                    for (arm,lo,hi) in arms {
                        for pose in poses {
                            let d=center+pose.offset-arm
                            if d.length>hi {
                                center=center-d.normalized*(d.length-hi+0.001)
                                needsCorrection=true
                            }
                        }
                        for (x,y) in zip(poses,poses.dropFirst()) {
                            let v=y.offset-x.offset,w=center+x.offset-arm
                            let t=max(0,min(1,-w.dot(v)/max(v.dot(v),1e-12)))
                            let d=w+v*t
                            if d.length<lo {
                                let n=d.length>1e-7 ? d.normalized : Vec2(0,1)
                                center=center+n*(lo-d.length+0.001)
                                needsCorrection=true
                            }
                        }
                    }
                    if !needsCorrection,center.x.isFinite,center.y.isFinite { return center }
                }
            }
            return nil
        }

        // A shot has its own duration. Map its last frame and the next
        // first frame to exactly the same contact pose, including shutter
        // samples within the interval between those two frame centres.
        struct Clock {
            let windows:[(start:Double,stop:Double)]
            func phase(_ time:Double) -> Double {
                for (i,w) in windows.enumerated() where time<=w.stop {
                    let part=max(0,(time-w.start)/(w.stop-w.start))
                    return (Double(i)+part)/Double(windows.count)
                }
                return 1
            }
            func seconds(_ u:Double) -> Double {
                let p=min(1,max(0,u))*Double(windows.count)
                let i=min(windows.count-1,max(0,Int(ceil(p-1e-10))-1))
                let w=windows[i]
                return w.start+min(1,max(0,p-Double(i)))*(w.stop-w.start)
            }
        }

        func times(first:Double,last:Double,seam:Double?,clock:Clock?=nil) -> [Double] {
            if let clock { return poses.map { clock.seconds($0.at) } }
            return poses.map { key in
                guard let seam else { return first+(last-first)*key.at }
                if key.at<=0.5 { return first+2*key.at*(seam-1/24.0-first) }
                return seam+(2*key.at-1)*(last-seam)
            }
        }
    }

    static func contactInstructions(_ segments:Int) -> String {
        if segments==1 {
            return "contact uses 2–9 increasing integer rows [percent,dx,dy] over the operation. Choose first contact in 15…35 and the last hold in 65…85 or 100. Separate keys by at least 4."
        }
        let total=100*segments
        return "contact uses 2…\(min(96,segments*9)) integer rows [time,dx,dy], increasing by at least 2. Use ONE continuous clock across \(segments) consecutive contact shots. Each shot occupies 100 units regardless of duration. The first starts at 0, the second at 100 and the full run ends at \(total). Start contact within 0…99. Stay locked over every cut. Last hold must fall in \(total-99)…\(total). Walk entirely within the hold. Specify each action in its own time interval."
    }
    static let sharedInstructions="""

    Two actors physically support this single rigid object. Draw its shape and both actual contact surfaces yourself. Keep the construction true to the story. Include a top-level "grips":[x0,y0,x1,y1,size] of five integers. The first four are actual coordinates in the object's own paths, each in -240…240. Specify a point just INSIDE each visible painted support, left actor's palm first, right actor's palm second. x1 minus x0 must span at least 30 percent of the painted width. You may offset the heights independently. Choose size, the object's longest dimension on the 1920-wide stage, in 36…1440 pixels, with scaled width at least 16. Size the actual object to the chosen stage marks and the story. Account for each actor's arms and the separation of the two grasp points AFTER uniform scaling. Keep both ends in the shot. Do not draw the actors.
    Direct the painter order and lifetime of the object with top-level "exposure":{"depth":"front" or "behind","shots":[first,last]}. Required. Include all shots marked object referenced, even before or after direct contact. Choose whether it is in front of BOTH people or behind BOTH, according to the actual staging and which surfaces are meant to be seen. Read the adjacent beats. Use inclusive one-based film shot numbers covering all shared contacts in the same place. Include earlier and later shots whenever the object is already present or remains present. Before contact its initial position holds, afterwards the last position holds. Do not extend across locations. The size and vertical path must allow the action and faces to read. Only for intentional foreground concealment called for by the story, add "conceal":true within exposure.
    Also direct their joint action with top-level "contact". Each row is a pose of this object while the two hands are locked. End the last hold at the end of the clock to hold through the last shot or earlier to release. Specify dx,dy in actual stage pixels, right and down positive, each within ±120. Change from the first offset specifies movement from first contact. After drawing both actors you can set an exact stage centre. Leave exposure.center out of this first drawing. Make each change achievable by the actors. A lift needs an upward change, a push/pull a horizontal change. Actor walking translation is already carried by the rig. Decide the path, its weight, pauses and whether the final pose is held from the story. Only your keys move the object within their hands.
    """

    func sharedBinding(_ drawing:VectorArt) throws -> (points:[Vec2],size:Double) {
        let bounds=drawing.bounds,extent=max(bounds.width,bounds.height)
        guard !operates,!bounds.isEmpty,let g=grips,g.count==5,
              g.prefix(4).allSatisfy({ (-240...240).contains($0) }),(36...1440).contains(g[4]),
              Double(g[2]-g[0])>=bounds.width*0.30,extent>0,Double(g[4])*bounds.width/extent>=16 else {
            throw DirectionFailure("双人道具请给出 grips=[左握点x,y,右握点x,y,画面长边]，左、右两点至少横跨物件宽度的 30%，长边为 36–1440 的整数，画面宽度至少 16。")
        }
        let points=[Vec2(Double(g[0]),Double(g[1])),Vec2(Double(g[2]),Double(g[3]))]
        let inside=DirectorDrawing.Retouch.paintCoverage(drawing,tolerance:0)
        for (i,p) in points.enumerated() {
            guard inside(p) else {
                throw DirectionFailure("第 \(i+1) 个握点落在物件墨迹之外。请在实际可见接触面内侧指定 grips 坐标。")
            }
        }
        return (points,Double(g[4]))
    }

    struct PalmBinding {
        let point:Vec2
        let size,angle:Double
    }

    func palmBinding(_ drawing:VectorArt) throws -> PalmBinding? {
        guard let g=grasp else { return nil }
        guard g.count==4,g.prefix(2).allSatisfy({ (-240...240).contains($0) }),
              (4...960).contains(g[2]),(-360...360).contains(g[3]),
              grips==nil,contact==nil,exposure==nil,!drawing.bounds.isEmpty else {
            throw DirectionFailure("grasp 是四个整数 [掌心局部 x,y,长边像素,初始顺时针角度]。坐标 ±240，长边 4…960，角度 ±360。不要与双人 grips 混用。")
        }
        let point=Vec2(Double(g[0]),Double(g[1]))
        var fixed=drawing
        if let lid {
            guard (1...drawing.shapes.count).contains(lid.wall) else { throw DirectorInk.required }
            fixed=VectorArt(shapes:Array(drawing.shapes.prefix(lid.wall)))
        }
        guard DirectorDrawing.Retouch.paintCoverage(fixed,tolerance:0)(point) else {
            throw DirectionFailure("grasp 握点必须在实画的固定部分内部，不能在空隙或仅在活动盖面上。请核对你画出的路径和局部坐标。")
        }
        return PalmBinding(point:point,size:Double(g[2]),angle:Double(g[3]))
    }

    static func commission(name:String,board:DirectorBoard) -> String {
        var pen=board.caseAction(for:name) ? lidInstructions : instructions
        if !board.caseAction(for:name),board.requiresSharedGrips(name) || board.requiresGrasp(name) {
            pen=pen.replacingOccurrences(of:"with the silhouette centered at (0,0)",
                with:"using one shared local coordinate space for the silhouette and grip coordinates. Your contact determines placement")
        }
        if !board.caseAction(for:name),board.originalLook != nil { pen+="\n"+originalArtInstructions }
        if board.requiresSharedGrips(name) { pen+="\n"+sharedInstructions+"\n"+contactInstructions(board.contactSegments(name)) }
        if board.requiresGrasp(name) {
            pen+="""

            This object must contact a real palm. Include the additional top-level field "grasp":[x,y,size,angle] with four integers. Pick the exact point on your own painted contour where a palm holds it. Use local drawing coordinates within ±240, INSIDE solid paint. On hinged objects use the fixed base only. This point stays attached to the hand and acts as a pivot. Set size to the longer dimension of the drawn object on the 1920×1080 stage BEFORE the camera zooms (4…960 pixels). An adult figure is roughly 480 pixels tall. Decide scale by comparing the object to the body and the action. Choose the starting orientation in clockwise degrees relative to your drawing (-360…360). Your grip is used for all cuts including transfers. Omit grips, contact and exposure.
            """
        }
        return pen
    }

    func checkMechanism(name:String,board:DirectorBoard,fresh:Bool=false) throws {
        if grasp != nil {
            _=try palmBinding(art())
        } else if fresh,board.requiresGrasp(name) {
            throw DirectionFailure("请提交单人持物的 grasp=[局部 x,y,舞台长边像素,初始顺时针角度]。四个整数。")
        }
        if board.requiresSharedGrips(name) {
            _=try sharedBinding(art())
            if let exposure { _=try exposure.interval(name,board) }
            else if fresh,board.novelLayout==true {
                throw DirectionFailure("请自行决定共同道具在人物前方或后方、出现和离开的镜号，提交 exposure.depth 和 exposure.shots。")
            }
            let track=try Support(contact,segments:board.contactSegments(name))
            if let series=board.sharedSeries(name),series.count>1 {
                for (j,i) in series.enumerated() {
                    let a=Double(j)/Double(series.count),b=Double(j+1)/Double(series.count)
                    var rows=[track.offset(a)]
                    rows+=track.poses.filter { $0.at>a && $0.at<b }.map(\.offset)
                    rows.append(track.offset(b))
                    let parts=zip(rows,rows.dropFirst())
                    if board.shots[i].moves.contains("共同抬举"),!parts.contains(where:{ $0.y>$1.y+1e-6 }) {
                        throw DirectionFailure("第 \(i+1) 镜对应 contact 的 \(j*100)…\((j+1)*100)，抬起时应有向上位移。")
                    }
                    if board.shots[i].moves.contains("共同推拉"),!parts.contains(where:{ abs($0.x-$1.x)>1e-6 }) {
                        throw DirectionFailure("第 \(i+1) 镜在 contact 的 \(j*100)…\((j+1)*100) 内需要实际推拉位移。")
                    }
                }
            }
            let moves=board.shots.filter { $0.prop==name }.flatMap(\.moves)
            if moves.contains("共同抬举"),!track.rises {
                throw DirectionFailure("抬举的 contact 中要有实际向上的位移，y 向下为正。请自己给出各个受力时刻与位置。")
            }
            if moves.contains("共同推拉"),!track.slides {
                throw DirectionFailure("共同推拉的 contact 需要有可见的水平位移。")
            }
        } else if grips != nil || contact != nil || exposure != nil {
            throw DirectionFailure("仅双人共同操作的同一刚性物件需要 grips、contact 与 exposure。")
        }
        if board.caseAction(for:name) {
            guard operates,!fresh || lid != nil else {
                throw DirectionFailure("开合动作需要模型画出底板与盖面，并给出 lid 轴线和分面索引。")
            }
            _ = try mechanism()
        } else if operates {
            throw DirectionFailure("普通道具请提供完整路径，省略 lid。")
        }
    }

    static let instructions = """
    Draw ONE original animation prop from the input. Return one JSON object with paths, a nonempty array of coloured path strings.
    Draw 4-24 fills or open strokes, absolute coordinates -240...240 on both axes, with the silhouette centered at (0,0). Make the object identifiable, with accurate shape, coherent lighting and details. No text, backdrop, actor or external file. Begin each path with six RGB hex digits. For an M fill use M x y followed by L x y, Q cx cy x y or C cx cy cx cy x y, ending Z.
    """
    static func input(name:String,brief:String,board:DirectorBoard) -> String {
        let beats = board.shots.filter { $0.prop == name }.map(\.beat).joined(separator:" / ")
        var shared=""
        if board.requiresSharedGrips(name) {
            var place=board.setting
            let sequence=board.sharedSeries(name)
            if let sequence,sequence.count>1 {
                shared+="\n"+contactInstructions(sequence.count)
            }
            for (i,s) in board.shots.enumerated() {
                if let change=s.location { place=change }
                shared+="\nFilm shot \(i+1), \(place), \(s.lens), object referenced \(s.prop==name), direct contact \(s.prop==name && s.sharedContact). \(s.beat)"
                guard s.prop==name,s.sharedContact,s.end.count==2 else { continue }
                if let sequence,sequence.count>1 {
                    let start=(i-sequence.lowerBound)*100
                    shared+="\nThis shot spans contact times \(start)…\(start+100)."
                }
                let gap=19.2*(Double(s.end[1])-Double(s.end[0]))
                let positions=s.end.map { Int((19.2*Double($0)).rounded()) }
                if let angles=s.palmAngles {
                    shared+="\nTheir approved wrist-to-contact angles are \(angles) degrees clockwise from screen right. Place real support surfaces for these grips."
                }
                shared+="\nActors' marks on the 1920-wide stage \(positions) px. Gap \(Int(gap.rounded())) px. Actions \(s.moves)."
            }
        }
        return "Object: \(name)\(shared)\nDesign: \(board.propDesigns?[name] ?? name)\nShared art direction: \(board.sharedAssetDirection)\nStory data: \(brief)\nRelevant shots: \(beats)"
    }
    static let originalArtInstructions = """
    For this original art subject, paint the same physical prop as a solid readable silhouette. Give it broad visible light and shadow surfaces shaped for the material you designed. Use the supplied original look as tonal reference. Keep both broad, connected planes directly touching along a visible edge on the main silhouette, even after painting the details. Leave at least a tenth of the subject in each, with strong lightness separation. Detached bright chips, scattered texture and outlines alone cannot establish volume. Leave the grip and contact faces smooth; do not add unrelated objects, floor, annotations or a backdrop.
    """

    /// The tonal grid can cover a very thin gap. Check the final painted
    /// object, after the finishing pass, against the actual contour edges.
    /// An independent glint or a separated part requires a decision by the
    /// artist, never a connector drawn by the renderer.
    struct Mount:Decodable,Equatable,Sendable {
        struct Decision:Decodable,Equatable,Sendable {
            let members:[Int]
            let by:[Double]?
            let add:[String]?
            let separate:Bool?
        }
        let links:[Decision]

        struct Report:Encodable,Sendable {
            let members:[Int]
            let nearestOnGroup,nearestOnBody:[Double]
            let gap:Double
            let containsGrip:Bool
        }
        struct Separation {
            var a,b:Vec2
            var squared:Double
            mutating func test(_ point:Vec2,_ u:Vec2,_ v:Vec2,reverse:Bool) {
                let d=v-u
                let t=max(0,min(1,(point-u).dot(d)/max(1e-16,d.dot(d))))
                let edge=u+d*t,w=point-edge,n=w.dot(w)
                if n<squared { self=Separation(a:reverse ? edge : point,b:reverse ? point : edge,squared:n) }
            }
            static func lower(_ a:Rect,_ b:Rect) -> Double {
                let dx=max(0,a.minX-b.maxX,b.minX-a.maxX),dy=max(0,a.minY-b.maxY,b.minY-a.maxY)
                return dx*dx+dy*dy
            }
            static func best(_ a:DirectorScenery.ProductionContour,_ b:DirectorScenery.ProductionContour,
                             limit:Double) throws -> Separation? {
                guard lower(a.bounds,b.bounds)<limit else { return nil }
                var best=Separation(a:.zero,b:.zero,squared:limit)
                for loop in a.lines {
                    if let q=loop.first,b.contains(q) { return .init(a:q,b:q,squared:0) }
                }
                for loop in b.lines {
                    if let q=loop.first,a.contains(q) { return .init(a:q,b:q,squared:0) }
                }
                var visited=0
                for loop in a.lines {
                    for (p,q) in zip(loop,loop.dropFirst()) {
                        if visited%16==0 { try Task.checkCancellation() }
                        visited+=1
                        let r=q-p
                        let minX=min(p.x,q.x),minY=min(p.y,q.y)
                        let maxX=max(p.x,q.x),maxY=max(p.y,q.y)
                        for other in b.lines {
                            for (u,v) in zip(other,other.dropFirst()) {
                                let dx=max(0,minX-max(u.x,v.x),min(u.x,v.x)-maxX)
                                let dy=max(0,minY-max(u.y,v.y),min(u.y,v.y)-maxY)
                                if dx*dx+dy*dy>=best.squared { continue }
                                let d=v-u,w=u-p
                                let cross=r.x*d.y-r.y*d.x
                                if abs(cross)>1e-12 {
                                    let s=(w.x*d.y-w.y*d.x)/cross,t=(w.x*r.y-w.y*r.x)/cross
                                    if (0...1).contains(s),(0...1).contains(t) {
                                        let x=p+r*s
                                        return .init(a:x,b:x,squared:0)
                                    }
                                }
                                best.test(p,u,v,reverse:false)
                                best.test(q,u,v,reverse:false)
                                best.test(u,p,q,reverse:true)
                                best.test(v,p,q,reverse:true)
                                if best.squared==0 { return best }
                            }
                        }
                    }
                }
                return best.squared<limit ? best : nil
            }
        }

        static func reports(_ item:DirectorPropDrawing) throws -> [Report] {
            guard !item.operates,item.grasp != nil || item.grips != nil else { return [] }
            let art=try item.pathArt()
            guard art.shapes.count==item.paths.count,art.shapes.count<=48 else { throw DirectorInk.required }
            var contact=[Vec2]()
            if let point=try item.palmBinding(art)?.point { contact.append(point) }
            if item.grips != nil { contact=try item.sharedBinding(art).points }
            return try components(art.shapes,contact:contact)
        }

        /// Same winding, segment intersections and gap measurement for
        /// figures and hand props. An overlapping box is not a paint join.
        static func components(_ shapes:[VectorShape],contact:[Vec2]=[]) throws -> [Report] {
            try connections(shapes,contact:contact).map(\.gap)
        }
        struct Connection {
            let gap:Report
            let detached,attached:Int
        }
        static func connections(_ shapes:[VectorShape],contact:[Vec2]=[]) throws -> [Connection] {
            guard shapes.count<=128 else { throw DirectorInk.required }
            let outlines=shapes.map(DirectorScenery.ProductionContour.init)
            let active=outlines.indices.filter { outlines[$0].opacity>0.01 && !outlines[$0].bounds.isEmpty }
            guard let first=active.first else { return [] }
            // The same flattening tolerance as native fill hit-testing.
            // Union intersecting, nested or abutting shapes. Skip all later
            // pair checks once two islands are known to be one component.
            let tolerance=0.125
            var component=Array(outlines.indices)
            for i in active {
                try Task.checkCancellation()
                for j in active where j<i && component[i] != component[j] {
                    if try Separation.best(outlines[i],outlines[j],limit:tolerance*tolerance) != nil {
                        let from=max(component[i],component[j]),to=min(component[i],component[j])
                        for slot in active where component[slot]==from { component[slot]=to }
                    }
                }
            }
            let sets=Dictionary(grouping:active,by:{ component[$0] })
            guard sets.count>1 else { return [] }
            var main=component[first],weight=0.0
            for id in sets.keys.sorted() {
                guard let indices=sets[id] else { continue }
                let score=indices.reduce(0.0) { total,i in
                    let area=outlines[i].bounds
                    return total+area.width*area.height
                }
                if score>weight { main=id;weight=score }
            }
            guard let root=sets[main] else { throw DirectorInk.required }
            var result=[Connection]()
            func xy(_ p:Vec2) -> [Double] { [p.x,p.y].map { ($0*1000).rounded()/1000 } }
            for id in sets.keys.sorted() where id != main {
                guard let ids=sets[id] else { continue }
                var near:Separation?
                var from=0,to=0
                for i in ids {
                    let box=outlines[i].bounds
                    let sorted=root.sorted {
                        Separation.lower(box,outlines[$0].bounds)<Separation.lower(box,outlines[$1].bounds)
                    }
                    for j in sorted {
                        let limit=near?.squared ?? Double.infinity
                        if Separation.lower(box,outlines[j].bounds)>=limit { break }
                        if let closer=try Separation.best(outlines[i],outlines[j],limit:limit) {
                            near=closer
                            from=i
                            to=j
                        }
                    }
                }
                guard let found=near else { throw DirectorInk.required }
                let grip=contact.contains { q in ids.contains { outlines[$0].contains(q) } }
                let info=Report(members:ids,nearestOnGroup:xy(found.a),nearestOnBody:xy(found.b),
                                gap:(sqrt(found.squared)*1000).rounded()/1000,containsGrip:grip)
                result.append(.init(gap:info,detached:from,attached:to))
            }
            return result
        }

        static let instructions="""
        Inspect the disconnected parts of your own finished handheld drawing in light of the story. The measurements list separate groups of paths and the two closest points on their actual outlines. Decide whether they belong to the object's silhouette. Keep the design, weight and grasp. Return exactly {"links":[...]} with one decision per listed group in order. Copy its zero-based members array. Give exactly one additional key per decision. "by":[dx,dy] translates every contour of that group, including its reflections. Make it touch or slightly overlap the intended edge. Each component within ±240, decimals allowed. A group containing a grip cannot move. Or "add":[path strings] for one to four complete new contours you draw to bridge the gap, under the existing path limit. They appear above all prior strokes. Each path begins with six RGB digits and uses absolute M,L,Q,C and closes with Z. Or "separate":true only for deliberately detached accents, shine or independent parts. You are responsible for the appearance. Do not move the original body, grip or other paths. Units are object coordinates, x right and y down, ±240. No new lighting or movement commands.
        """

        static func input(_ item:DirectorPropDrawing,groups:[Report],brief:String,name:String) throws -> String {
            struct Sheet:Encodable {
                let name:String
                let paths:[String]
                let grasp,grips:[Int]?
                let disconnected:[Report]
                let remainingPaths:Int
            }
            let sheet=Sheet(name:name,paths:item.paths,grasp:item.grasp,grips:item.grips,
                            disconnected:groups,remainingPaths:48-item.paths.count)
            let data=try JSONEncoder().encode(sheet)
            guard data.count<=120_000 else { throw DirectorInk.required }
            return DirectorBoard.storyField(brief)+"\nDrawing data:\n"+String(decoding:data,as:UTF8.self)
        }

        func resolved(_ item:DirectorPropDrawing,_ groups:[Report],name:String,board:DirectorBoard) throws -> DirectorPropDrawing {
            guard links.map(\.members)==groups.map(\.members),!groups.isEmpty else {
                throw DirectionFailure("links 顺序与 disconnected 一致。每一项照抄完整 members，并给 by、add、separate 中的一种。")
            }
            var next=item,retained=Set<Int>()
            for (decision,group) in zip(links,groups) {
                let id=group.members
                if let offset=decision.by,decision.add==nil,decision.separate==nil {
                    guard !group.containsGrip,offset.count==2,offset.allSatisfy({ $0.isFinite && abs($0)<=240 }) else {
                        throw DirectionFailure("错位组 \(id) 只能在不带握点时整组移动。by 需 [dx,dy]，各在 ±240 内。")
                    }
                    let shift=DirectorInk.Registration(scale:1,dx:offset[0],dy:offset[1])
                    for n in id { next.paths[n]=shift.path(item.paths[n]) }
                } else if let ink=decision.add,decision.by==nil,decision.separate==nil {
                    guard (1...4).contains(ink.count),next.paths.count+ink.count<=48 else {
                        throw DirectionFailure("一次连接补 1…4 笔，道具总计不超过 48 笔。")
                    }
                    for row in ink {
                        let fields=row.split(whereSeparator:{ $0.isWhitespace || $0=="," })
                        guard row.utf8.count<=1500,fields.count>=3,fields[1]=="M" else {
                            throw DirectionFailure("连接笔须在六位 RGB 后给 M 开头的独立绝对路径。")
                        }
                        next.paths.append(try DirectorInk.prop.compile(row))
                    }
                } else if decision.separate==true,decision.by==nil,decision.add==nil {
                    retained.formUnion(id)
                } else { throw DirectionFailure("每个分离组只允许一种决定，分离请明确写 separate:true。") }
            }
            try next.checkMechanism(name:name,board:board,fresh:true)
            _=try next.checkedArt(requireVolume:true)
            let remaining=try Self.reports(next)
            if let group=remaining.first(where:{ !Set($0.members).isSubset(of:retained) }) {
                throw DirectionFailure("组 \(group.members) 仍未接上主体，距离 \(group.gap)。结合初稿的两处最近点调整，重交所有组的决定。")
            }
            return next
        }
    }

    /// On the actual uncovered component, report where each end of
    /// a linear wash can occupy a *connected* area. Use the same flood
    /// as acceptance, here on projected coordinates, without trying
    /// colours or inserting a wash into the artist's document.
    private static func washSpan(_ slot:Int,shape:VectorShape,top:[Int],side:Int,
                                 box:Rect,total:Int,minimum:Int) throws -> String {
        let field=DirectorInk.paintBox([shape])
        guard !field.isEmpty,field.width>0,field.height>0,
              top.count==side*side else { return "" }
        let visible=top.indices.filter { top[$0]==slot }
        guard visible.count*100>=30*total else { return "" }
        var spans=[String]()
        let surface=top.map { $0==slot ? slot : -1 }
        for angle in [0,45,90,135] {
            try Task.checkCancellation()
            let dir=Vec2(cos(Double(angle)*Angle.deg2rad),sin(Double(angle)*Angle.deg2rad))
            var amounts=[Int?](repeating:nil,count:top.count)
            for i in visible {
                let p=Vec2(box.minX+(Double(i%side)+0.5)*box.width/Double(side),
                           box.minY+(Double(i/side)+0.5)*box.height/Double(side))
                let offset=Vec2((p.x-field.minX)/field.width-0.5,(p.y-field.minY)/field.height-0.5)
                amounts[i]=Int((1000*max(0,min(1,0.5+offset.dot(dir)))).rounded())
            }
            // A sentinel separation outside [0,1000] asks for the
            // largest component's thresholds, never an acceptance.
            let limits=DirectorDrawing.rampEvidence(amounts,surface:surface,side:side,minimum:minimum,
                visible:total,scale:1,separation:1001,lightness:{ $0 },distinct:{ _,_ in false })
            guard limits.area>0,limits.upper>limits.lower else { continue }
            let range=limits.upper-limits.lower
            let delta=(38_000+range-1)/range
            spans.append("[\(angle),\(limits.area),\(limits.lower),\(limits.upper),\(delta)]")
        }
        #if ANIMUSE_GLM_LIVE
        print("Online object axis · #\(slot) · \(spans.joined(separator:" "))")
        #endif
        guard !spans.isEmpty else { return "" }
        return "\nPath #\(slot) after overlap. Rows [angle degrees, connected cells, low-axis position, high-axis position, estimated minimum endpoint luma difference for a plain linear blend]. Positions on a 0 to 1000 scale delimit two connected zones of at least \(minimum) cells. Reverse direction with 180 degrees. A luma difference over 255 cannot be obtained by a plain linear wash. You can move the intermediate stops inside the visible interval. \(spans.joined(separator:" "))"
    }

    /// Measure the finished painted stack, not the number of submitted paths
    /// or the count of declared colors. This is a coverage check, not an art rating.
    func checkedArt(requireVolume:Bool) throws -> VectorArt {
        let drawing=try art()
        guard requireVolume else { return drawing }
        let box=drawing.bounds
        // Preserve the native paint order. Read the model's actual
        // graduated paint, including the stroke immediately below it.
        let grid=washes==nil ? 24 : 48
        var pixels=[Int](repeating:-1,count:grid*grid)
        var surface=pixels,painted=pixels
        for (slot,shape) in drawing.shapes.enumerated() {
            try Task.checkCancellation()
            guard let rgb=DirectorCelPaint.rgb(shape.fillHex),shape.opacity>0 else { continue }
            let ring=LiveCloth.polygon(shape)
            guard ring.count>=3,let last=ring.last else { continue }
            let tone=(2126*rgb[0]+7152*rgb[1]+722*rgb[2])/10_000
            let wash=shape.gradient==nil ? nil : DirectorScenery.ProductionContour(shape)
            for y in 0..<grid {
                let row=box.minY+(Double(y)+0.5)*box.height/Double(grid)
                var prior=last
                var hits=[(x:Double,delta:Int)]()
                for next in ring {
                    if (prior.y>row) != (next.y>row) {
                        let t=(row-prior.y)/(next.y-prior.y)
                        hits.append((prior.x+t*(next.x-prior.x),next.y>prior.y ? 1 : -1))
                    }
                    prior=next
                }
                hits.sort { $0.x < $1.x }
                var i=0, winding=0
                for x in 0..<grid {
                    let column=box.minX+(Double(x)+0.5)*box.width/Double(grid)
                    while i<hits.count,hits[i].x<=column { winding+=hits[i].delta;i+=1 }
                    guard winding != 0 else { continue }
                    let sample=wash?.color(Vec2(column,row))
                    let light=sample.map { (0.2126*$0.r+0.7152*$0.g+0.0722*$0.b)*255 } ?? Double(tone)
                    let a=(sample?.a ?? 1)*shape.opacity
                    let priorTone=pixels[y*grid+x]
                    // Translucent fragments outside the silhouette never
                    // prove a solid plane against an unknown environment.
                    if priorTone>=0 || a>=0.995 {
                        let value=light*a+Double(max(0,priorTone))*(1-a)
                        pixels[y*grid+x]=max(0,min(255,Int(value.rounded())))
                        surface[y*grid+x]=a>=0.995 && wash != nil ? slot : -1
                        painted[y*grid+x]=a>=0.995 ? slot : -1
                    }
                }
            }
        }
        var frequencies=[Int](repeating:0,count:256)
        for tone in pixels where tone>=0 { frequencies[tone]+=1 }
        let total=frequencies.reduce(0,+),minimum=max(10,(total+9)/10)
        guard total>=64 else { throw DirectionFailure("道具可见的主体面积过小，请先画完整轮廓。") }
        var low=0, high=255, n=0
        for tone in 0...255 {
            n+=frequencies[tone]
            if n>=minimum { low=tone;break }
        }
        n=0
        for tone in stride(from:255,through:0,by:-1) {
            n+=frequencies[tone]
            if n>=minimum { high=tone;break }
        }
        let report="亮度范围 \(low)…\(high)，相差 \(high-low)，目标为至少 38。以物体可见区 \(total) 格计，每端至少 \(minimum) 格。"
        let gridInk:[Int?]=pixels.map { $0<0 ? nil : $0 }
        let proof=DirectorDrawing.planeEvidence(gridInk,side:grid,minimum:max(8,(total*8+99)/100)) {
            abs($0-$1)>=38
        }
        // A disconnected object needs new geometry. For a connected
        // one, show the artist the *visible* area per contour so pigment
        // alone can be revised without moving the working grip or pivot.
        var observed=""
        func modelling(_ message:String) throws -> DirectionFailure {
            guard !operates,drawing.shapes.count==paths.count,
                  proof.largest*100>=total*72 else { return DirectionFailure(message) }
            var areas=Array(repeating:0,count:paths.count)
            for slot in painted where paths.indices.contains(slot) { areas[slot]+=1 }
            let ids=paths.indices.filter { areas[$0]>0 }.sorted {
                areas[$0]==areas[$1] ? $0<$1 : areas[$0]>areas[$1]
            }
            guard let lead=ids.first,areas[lead]>=max(8,minimum/2) else { return DirectionFailure(message) }
            let rows=ids.prefix(16).map { j in
                "#\(j) \(drawing.shapes[j].fillHex) \(areas[j])"
            }
            let chart="Visible object cells \(total) on \(grid)x\(grid). Largest connected silhouette \(proof.largest). Visible path ID, original paint and uncovered cell count, largest first, at most 16 entries:\n"+rows.joined(separator:"\n")
            #if ANIMUSE_GLM_LIVE
            print("Online object values · \(ids.count) surfaces · \(areas[lead])/\(total) on #\(lead) · span \(high-low) · linked \(proof.largest)")
            #endif
            let range=try Self.washSpan(lead,shape:drawing.shapes[lead],top:painted,side:grid,
                                        box:box,total:total,minimum:minimum)
            return DirectionFailure(message,redraw:.objectTones(chart+observed+range))
        }
        guard high-low>=38 else {
            throw try modelling(report+"请给道具主体画出可见的相接明暗面，单体物件可在大面积的原笔上用 shading。保留原有造型和握点。")
        }
        var adjacent=proof.adjoining
        if !adjacent,surface.contains(where:{ $0>=0 }) {
            let ramp=DirectorDrawing.rampEvidence(gridInk,surface:surface,side:grid,minimum:minimum,
                                                    visible:total,scale:grid/24,separation:38,
                                                    lightness:{ $0 },distinct:{ abs($0-$1)>=38 })
            adjacent=ramp.accepted
            if ramp.path>=0 {
                observed="\nExisting wash on #\(ramp.path) has \(ramp.area) connected visible cells. The actual connected light and shadow differ by \(ramp.difference) luma units (minimum 38), with \(ramp.crossings) gradual transitions (minimum \(4*(grid/24))). A large range over the whole object alone cannot prove modelling."
            }
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled {
                print("Online object ramp · slot \(ramp.path) · \(ramp.area)/\(total) · contrast \(ramp.difference) · \(ramp.crossings) cross sections · accepted \(ramp.accepted)")
            }
            #endif
        }
        guard proof.largest*100>=total*72,adjacent else {
            throw try modelling(report+"道具主体需要连贯轮廓和沿同一条边相接的大块亮暗面。请把高光和阴影画在主体上，去掉孤立色片和碎点。")
        }
        return drawing
    }
    func art() throws -> VectorArt {
        if operates { return try mechanism().art }
        return try pathArt()
    }

    func pathArt() throws -> VectorArt {
        func bad(_ reason:String) -> DirectionFailure {
            #if ANIMUSE_GLM_LIVE
            print("Online prop bounds · "+reason)
            #endif
            return DirectionFailure("原创道具检查。"+reason)
        }
        let contours = paths.flatMap(contoursAsWritten)
        guard (4...48).contains(contours.count) else {
            throw bad("展开后有 \(contours.count) 条轮廓，需 4…48 条。每条独立闭合，沿用原物件的形状与次序。")
        }
        var outside=[Int]()
        for (i,path) in contours.enumerated() {
            try Task.checkCancellation()
            if DirectorInk.prop.coordinates(path)==nil { outside.append(i) }
        }
        if !outside.isEmpty {
            throw bad("第 \(outside.prefix(8)) 笔不合规（从 0 计），展开后每笔 2…36 段，端点和控制柄均须在 −240…240 内。")
        }
        var art = DirectorPart("prop",0,0,contours.joined(separator:"\n")).art
        if let washes {
            guard washes.count<=48,art.shapes.count==paths.count,casework==nil else {
                throw bad("渐变需要每条 paths 对应一个色面，当前 \(paths.count) 条指令对应 \(art.shapes.count) 面。渐变组最多 48 个。")
            }
            var covered=Set<Int>()
            for band in washes {
                for i in try band.indices(paths.count) {
                    guard covered.insert(i).inserted else { throw bad("第 \(i) 笔（从 0 计）的渐变重复，请只保留一次。") }
                    try band.wash.paint(&art.shapes[i])
                }
            }
        }
        let b = art.bounds
        guard art.shapes.count==contours.count,!b.isEmpty else {
            throw bad("收到 \(contours.count) 条轮廓，只能读取 \(art.shapes.count) 条或没有实际面积。")
        }
        func n(_ x:Double) -> Double { (x*10).rounded()/10 }
        let size="外框 \(n(b.width))×\(n(b.height))，中心 [\(n(b.center.x)),\(n(b.center.y))]。"
        guard b.width>=24,b.height>=12 else { throw bad(size+"宽至少 24，高至少 12。") }
        // A valid painted grip already supplies the registration. Never
        // translate the drawn paths or the grip to meet an origin guess.
        if abs(b.center.x)>60 || abs(b.center.y)>60 {
            if grips != nil,!operates,grasp==nil {
                _=try sharedBinding(art)
            } else if grasp != nil,!operates {
                _=try palmBinding(art)
            } else {
                throw bad(size+"无独立握点的物件中心每轴须在 ±60 以内。")
            }
            #if ANIMUSE_GLM_LIVE
            print("Online grip registration · \(n(b.center.x)),\(n(b.center.y)) · verified on original paint")
            #endif
        }
        return art
    }
}

/// Same-actor guard for a visual repair pass: trusted part names, rounded numbers and verified colours only.
struct DirectorIdentityAnchor {
    private static func joints(_ parts:[String:Seal],_ other:[String:Seal]=[:]) -> [String] {
        let present=Set(parts.keys).union(other.keys)
        return DirectorPartLayout.names.filter(present.contains) +
            present.filter { DirectorPartLayout.freeOwner($0) != nil }.sorted()
    }
    private static let slack = 0.25
    private struct Swatch {
        let ink:String
        let share:Double
        let y:Double
    }
    private struct Seal {
        let width:Double, height:Double, centre:Vec2, pivot:Vec2
        let main:[String], present:[String]
        let swatches:[Swatch]
    }
    private struct Reading { let parts:[String:Seal]; let head:Seal; let torso:Seal; let total:Rect }
    private let reading:Reading
    let prompt:String
    /// Only fixed joint names, numeric ratios and verified RGB appear here.
    /// No SVG, path commands, local filenames or untrusted model prose.
    let modelSheet:String
    init(parts:[DirectorPart]) throws {
        let r = try Self.checked(parts); reading = r
        let kept = Self.joints(r.parts).compactMap { name -> (String,Seal)? in r.parts[name].map { (name,$0) } }
        let rows = kept.map { name,part -> String in
            let bands = part.swatches.prefix(4).map {
                "\($0.ink)@\(Self.round($0.y*100))"
            }.joined(separator:" ")
            return "\(name) \(Self.round(part.pivot.x*100)),\(Self.round(part.pivot.y*100)) "+bands
        }
        let attachments = kept.compactMap { name,piece -> String? in
            guard let owner = DirectorPartLayout.owners[name],let parent = r.parts[owner] else { return nil }
            let y = Self.percent(piece.centre.y-parent.centre.y,parent.height)
            let extent = Self.percent(piece.height,r.total.height)
            return "\(name) on \(owner) centreY \(y)% of owner height from centre, height \(extent)% of actor"
        }
        let garment = attachments.isEmpty ? "" : "\nWardrobe registration:\n"+attachments.joined(separator:"\n")
        modelSheet = "Model sheet. For each part, pivot x,y in percent of its own box, then material RGB@vertical centre percent from top. Match the original colours and relative heights. Adapt foreshortening to the view.\n"+rows.joined(separator:"\n")+garment
        prompt = (["parts "+Self.listed(r.parts)] + kept.map { "\($0.0) W\(Self.round($0.1.width)) H\(Self.round($0.1.height)) "+$0.1.main.joined(separator:" ") } +
                  ["head/torso-height \(Self.percent(r.head.height,r.torso.height)) head-height/total-height \(Self.percent(r.head.height,r.total.height))",
                   "total-height \(Self.round(r.total.height)) total-width \(Self.round(r.total.width))"]).joined(separator:"\n")
    }

    /// Contour and joint repairs, a paint-order shuffle and small colour shifts pass.
    /// Another part list, other main colours or anything beyond ±25 % is refused by name.
    func validate(_ revised:[DirectorPart]) throws {
        let now = try Self.checked(revised)
        guard Set(now.parts.keys) == Set(reading.parts.keys) else {
            throw DirectionFailure("返修后的部件与原演员不同（原 \(Self.listed(reading.parts))；返修 \(Self.listed(now.parts))），判定为换人，未采用。")
        }
        let (h, t) = (reading.head, reading.torso), (nh, nt) = (now.head, now.torso)
        for (a, b, what) in [(nh.width,h.width,"头部宽度"),(nh.height,h.height,"头部高度"),(nh.width/nh.height,h.width/h.height,"头部宽高比"),
                             (nt.width,t.width,"躯干宽度"),(nt.height,t.height,"躯干高度"),(nh.height/nt.height,h.height/t.height,"头身比例"),
                             (nh.height/now.total.height,h.height/reading.total.height,"头部占全身比例"),(now.total.height,reading.total.height,"全身高度"),
                             (now.total.width,reading.total.width,"全身宽度")] {
            guard a >= b*(1-Self.slack), a <= b/(1-Self.slack) else { throw DirectionFailure("返修后的\(what)与原演员差异超过容差（原 \(String(format:"%.1f",b))，返修 \(String(format:"%.1f",a))），未采用。") }
        }
        for (name, a, b) in [("头",h,nh),("躯干",t,nt)] where !Self.sameColours(a,b) {
            throw DirectionFailure("返修后\(name)的主色与原演员不符（原 \(a.main.joined(separator:" "))；返修 \(b.main.joined(separator:" "))），判定为换人，未采用。")
        }
        try checkMaterials(now,angle:false)
        try Self.checkAttachments(reading,now)
        let place = { (a:Seal, b:Seal) -> Vec2 in Vec2((a.centre.x-b.centre.x)/b.width,(a.centre.y-b.centre.y)/b.height) }
        let before = place(h,t), after = place(nh,nt)
        guard abs(abs(after.x)-abs(before.x)) <= Self.slack, abs(after.y-before.y) <= Self.slack, (after.y < 0) == (before.y < 0) else {
            throw DirectionFailure("返修后头与躯干的相对位置与原演员不符，判定为换人，未采用。")
        }
    }

    func validateAngle(_ revised:[DirectorPart],against original:[DirectorPart]) throws {
        let now = try Self.checked(revised)
        guard Set(now.parts.keys) == Set(reading.parts.keys),
              Self.sameColours(reading.torso,now.torso),
              abs(now.total.height-reading.total.height) <= reading.total.height*0.15,
              abs(now.head.height/now.total.height-reading.head.height/reading.total.height) <= 0.07,
              let oldHead = original.first(where:{ $0.joint == "头" }),
              let newHead = revised.first(where:{ $0.joint == "头" }) else {
            throw DirectionFailure("另一角度的角色部件、身高、头身比例或服装主色与原角色不一致。")
        }
        try checkMaterials(now,angle:true)
        try Self.checkAttachments(reading,now)
        if let reference = oldHead.eyeLine,let candidate = newHead.eyeLine {
            guard abs(reference.y-candidate.y) <= 0.12,
                  (0.55...1.8).contains(candidate.height/reference.height) else {
                throw DirectionFailure("新视角的眼线高度或眼睛比例与主视角不一致，请核对头部和 eyeGroups。")
            }
        }
        guard Self.distinctPortrait(newHead.art,from:oldHead.art) else {
            throw DirectionFailure("另一角度需要重绘实际头部轮廓，不能只照搬、平移、缩放、镜像或添加装饰。")
        }
    }

    /// Compare paint-order-independent geometry both as drawn and in a
    /// normalized head box. Adding tiny highlights cannot replace a view.
    static func distinctPortrait(_ next:VectorArt,from previous:VectorArt) -> Bool {
        let paths = Set(next.shapes.map(\.commands))
        let minimum = max(3,paths.count/4)
        func changed(_ a:VectorArt,_ b:VectorArt) -> Bool {
            let reference = Set(b.shapes.map(\.commands))
            let total = a.shapes.reduce(0.0) { $0+area($1) }
            let edited = a.shapes.filter { !reference.contains($0.commands) }
            let amount = edited.reduce(0.0) { $0+area($1) }
            return total > 0 && amount >= total*0.08
        }
        func normalized(_ art:VectorArt) -> [[Int]] {
            let points = PointEditing.points(in:art)
            guard !points.isEmpty else { return [] }
            let box = Rect.bounding(points:points.map(\.position))
            guard box.width > 0,box.height > 0 else { return [] }
            var contours = Array(repeating:[Int](),count:art.shapes.count)
            for point in points {
                let x = (point.position.x-box.minX)/box.width
                let y = (point.position.y-box.minY)/box.height
                guard x.isFinite,y.isFinite else { return [] }
                contours[point.ref.shape].append(Int((x*128).rounded()))
                contours[point.ref.shape].append(Int((y*128).rounded()))
            }
            return contours
        }
        func redrawn(_ art:VectorArt,_ keys:[[Int]],against reference:[[Int]]) -> Bool {
            let different = Set(keys).subtracting(reference)
            guard !different.isEmpty,keys.count == art.shapes.count else { return false }
            var total = 0.0,edited = 0.0
            for (key,shape) in zip(keys,art.shapes) {
                let weight = area(shape)
                total += weight
                if different.contains(key) { edited += weight }
            }
            return total > 0 && edited >= total*0.08
        }
        let profile = normalized(next)
        for other in [previous,previous.transformed(by:.scale(-1,1))] {
            let reference = normalized(other)
            guard paths.subtracting(other.shapes.map(\.commands)).count >= minimum,
                  Set(profile).subtracting(reference).count >= 3,
                  changed(next,other),changed(other,next),
                  redrawn(next,profile,against:reference),redrawn(other,reference,against:profile) else { return false }
        }
        return true
    }

    /// Horizontal positions may reverse or foreshorten. Compare height
    /// along the owner, size relative to the actor and dominant trim inks.
    private static func checkAttachments(_ reference:Reading,_ next:Reading) throws {
        for name in Self.joints(reference.parts,next.parts) {
            guard let owner = DirectorPartLayout.owners[name] else { continue }
            let bad = DirectionFailure("另一视角的\(name)与定稿不一致，请保持在\(owner)上的位置、大小与饰边颜色。")
            if reference.parts[name] == nil && next.parts[name] == nil { continue }
            guard let a = reference.parts[name],let b = next.parts[name],
                  let parent = reference.parts[owner],let target = next.parts[owner] else { throw bad }
            let dy = (a.centre.y-parent.centre.y)/parent.height
            let nextY = (b.centre.y-target.centre.y)/target.height
            let size = (b.height/next.total.height)/(a.height/reference.total.height)
            let long = ["披风","后发","裙摆"].contains(name)
            guard abs(dy-nextY) <= (long ? 0.28 : 0.19),
                  size >= (long ? 0.64 : 0.48),size <= (long ? 1.55 : 2.1) else { throw bad }
            for swatch in a.swatches where swatch.share >= 0.18 {
                guard b.swatches.contains(where:{ $0.share >= 0.06 && Self.distance($0.ink,swatch.ink) <= 36 &&
                    abs($0.y-swatch.y) < 0.38 }) else { throw bad }
            }
        }
    }

    static func checkOtherView(_ proposed:[DirectorPart],other:[DirectorPart]?) throws {
        guard let other else { return }
        try checkAttachments(checked(other),checked(proposed))
        guard let a = proposed.first(where:{ $0.joint == "头" }),
              let b = other.first(where:{ $0.joint == "头" }),distinctPortrait(a.art,from:b.art) else {
            throw DirectionFailure("正面与背面使用了相同或近似复制的头部，请按指定视角重绘头发、脸部和外轮廓。")
        }
    }

    /// The rules that admit model art, read from the art itself.
    private static func checked(_ parts:[DirectorPart]) throws -> Reading {
        let bad = DirectionFailure("原画未通过模型图层校验，无法建立或比对同一演员锚点。")
        try DirectorPartLayout.check(parts)
        guard (14...DirectorDrawing.contourLimit(parts)).contains(parts.reduce(0) { $0+$1.art.shapes.count }) else { throw bad }
        var seals:[String:Seal] = [:], boxes:[Rect] = []
        for part in parts {
            let b = part.art.bounds
            // Art bounds already carry half the widest stroke plus one unit. The
            // drawing validator admits contours in x -240...240 and y -520...0,
            // and feet stand on y = 0, so the same art is admitted here.
            let pad = (part.art.shapes.map { $0.strokeWidth.isFinite ? $0.strokeWidth/2 : 0 }.max() ?? 0) + 1
            guard !part.art.shapes.isEmpty, !b.isEmpty, [b.minX,b.minY,b.maxX,b.maxY,part.pivot.x,part.pivot.y].allSatisfy(\.isFinite),
                  pad.isFinite, b.minX >= -241-pad, b.maxX <= 241+pad, b.minY >= -521-pad, b.maxY <= 1+pad, b.contains(part.pivot) else { throw bad }
            var areas:[String:Double] = [:], heights:[String:Double] = [:], sum = 0.0
            for shape in part.art.shapes {
                guard let ink = hex(shape.fillHex) else { throw bad }
                let a = area(shape)*min(1,max(0,shape.opacity)); guard a.isFinite else { throw bad }
                let y = (VectorArt(shapes:[shape]).bounds.center.y-b.minY)/b.height
                guard y.isFinite else { throw bad }
                heights[ink,default:0] += a*y
                areas[ink, default:0] += a; sum += a
            }
            // A part drawn only with flat contours has no colour to compare.
            // It still anchors; nothing about it is refused for its colour.
            let swatches = areas.compactMap { ink,amount -> Swatch? in
                guard sum > 0,amount > 0 else { return nil }
                return Swatch(ink:ink,share:amount/sum,y:(heights[ink] ?? 0)/amount)
            }.sorted { a,b in
                a.share == b.share ? a.ink < b.ink : a.share > b.share
            }
            var main = swatches.filter { $0.share >= 0.12 }.map(\.ink).sorted()
            if main.isEmpty, let top = swatches.first { main = [top.ink] }
            let pivot = Vec2((part.pivot.x-b.minX)/b.width,(part.pivot.y-b.minY)/b.height)
            seals[part.joint] = Seal(width:b.width,height:b.height,centre:b.center,pivot:pivot,
                                     main:main,present:swatches.filter { $0.share >= 0.04 || main.contains($0.ink) }.map(\.ink),
                                     swatches:swatches)
            boxes.append(b)
        }
        let all = boxes.dropFirst().reduce(boxes[0]) { $0.union($1) }
        guard DirectorInk.coversFigure(all), let head = seals["头"], let torso = seals["躯干"] else { throw bad }
        return Reading(parts:seals,head:head,torso:torso,total:all)
    }
    /// Trusted part names, in an order no paint-order shuffle can change.
    private static func listed(_ parts:[String:Seal]) -> String { joints(parts).joined(separator:" ") }
    private static func distance(_ a:String,_ b:String) -> Int {
        guard let x = DirectorCelPaint.rgb(a),let y = DirectorCelPaint.rgb(b) else { return 256 }
        return max(abs(x[0]-y[0]),abs(x[1]-y[1]),abs(x[2]-y[2]))
    }
    private static func sameColours(_ a:Seal,_ b:Seal) -> Bool {
        a.main.allSatisfy { m in b.present.contains { distance(m,$0) <= 36 } } &&
        b.main.allSatisfy { m in a.present.contains { distance(m,$0) <= 36 } }
    }

    private func checkMaterials(_ now:Reading,angle:Bool) throws {
        for label in Self.joints(reading.parts,now.parts) {
            guard let reference = reading.parts[label],let candidate = now.parts[label] else { continue }
            // Keep the leading fabric on each named piece. A tiny dot of
            // the old colour cannot stand in for a replaced sleeve or boot.
            if label != "头",label != "躯干",let base = reference.swatches.first,base.share >= 0.25 {
                guard candidate.swatches.contains(where:{
                    $0.share >= min(0.16,base.share/2) && Self.distance($0.ink,base.ink) <= 36
                }) else { throw DirectionFailure("\(label)的主要配色与演员定稿 \(base.ink) 不符，请保留原服装和配饰。") }
                if !angle,!(0.68...1.47).contains(candidate.height/reference.height) {
                    throw DirectionFailure("\(label)的长度与演员定稿差异过大，请核对身体比例。")
                }
            }
            guard label == "头" || label == "躯干" else { continue }
            for swatch in reference.swatches where swatch.share >= 0.12 {
                // A rear view legitimately hides the face and front trim.
                // Keep a visible upper hair/hat mass, never demand skin.
                if angle && (label != "头" || swatch.y > 0.36) { continue }
                let matching = candidate.swatches.filter { $0.share >= 0.04 && Self.distance($0.ink,swatch.ink) <= 36 }
                guard matching.contains(where:{ abs($0.y-swatch.y) <= (angle ? 0.38 : 0.26) }) else {
                    throw DirectionFailure("\(label)的 \(swatch.ink) 色块位置偏离定稿，请保留发色和服装色块的上下关系。")
                }
            }
        }
    }

    /// Snap only a large fill with one unambiguous nearby source colour.
    /// Tiny highlights, linework and close competing shades stay authored.
    func matchedPaint(_ revised:[DirectorPart]) throws -> [DirectorPart] {
        let candidate = try Self.checked(revised)
        return revised.map { part in
            guard let seal = reading.parts[part.joint],let now = candidate.parts[part.joint] else { return part }
            var art = part.art
            for i in art.shapes.indices {
                let shape = art.shapes[i]
                guard let ink = Self.hex(shape.fillHex),now.present.contains(ink),
                      Self.area(shape) >= now.width*now.height*0.035 else { continue }
                let matches = seal.present.filter { Self.distance(ink,$0) <= 18 }
                guard matches.count == 1,let target = matches.first,target != ink else { continue }
                art.shapes[i] = DirectorCelPaint.match(shape,to:target)
            }
            return part.withArt(art)
        }
    }
    /// Give a library actor a speech bank without repainting its costume
    /// or replacing authored limb chains. The new head and four cels share
    /// a single uniform transform around the two neck anchors.
    static func fittingSpeech(_ candidate:[DirectorPart],mouths:[[VectorShape]],onto original:[DirectorPart]) throws
        -> (parts:[DirectorPart],mouths:[[VectorShape]],transform:AffineTransform) {
        let bad = DirectionFailure("补绘口型需要保留原角色的头部比例与颈部轴点，请将四组口型放在同一张脸上。")
        guard let head = original.first(where:{ $0.joint == "头" }),
              let face = candidate.first(where:{ $0.joint == "头" }),
              mouths.count == 4,face.art.bounds.height > 0 else { throw bad }
        let scale = head.art.bounds.height/face.art.bounds.height
        guard (0.75...1.33).contains(scale) else { throw bad }
        let transform = AffineTransform.translation(head.pivot) * AffineTransform.scale(scale,scale) *
            AffineTransform.translation(-face.pivot)
        let replacement = face.art.transformed(by:transform)
        let box = replacement.bounds
        guard box.contains(head.pivot),
              abs(box.center.x-head.art.bounds.center.x) <= head.art.bounds.width*0.16,
              abs(box.center.y-head.art.bounds.center.y) <= head.art.bounds.height*0.16 else { throw bad }
        let poses = try mouths.map { paths -> [VectorShape] in
            let ink = VectorArt(shapes:paths).transformed(by:transform)
            let lip = ink.bounds
            guard !paths.isEmpty,!lip.isEmpty,box.contains(Vec2(lip.minX,lip.minY)),
                  box.contains(Vec2(lip.maxX,lip.maxY)) else { throw bad }
            return ink.shapes
        }
        var fitted = head.withArt(replacement).withHair(face.hair?.map { $0.transformed(transform) })
        if let groups=face.eyeGroups,groups.count==2 {
            fitted=fitted.withEyes(groups)
            guard fitted.eyeGroups==groups else { throw bad }
        } else {
            fitted=fitted.withProfileEye(face.profileEye)
        }
        fitted.portrait=face.portrait
        return (original.map { $0.joint == "头" ? fitted : $0 },poses,transform)
    }

    private static func round(_ v:Double) -> Int { Int(v.rounded()) }
    private static func percent(_ a:Double,_ b:Double) -> Int { Int((a/b*100).rounded()) }
    /// Six ASCII hex digits; a '#' prefix and an alpha suffix are dropped.
    private static func hex(_ text:String) -> String? {
        var s = Array(text.uppercased()); if s.first == "#" { s.removeFirst() }
        guard (6...8).contains(s.count), s.allSatisfy({ $0.isHexDigit && $0.isASCII }) else { return nil }
        return String(s.prefix(6))
    }
    /// Shoelace area of one closed contour; curves are sampled, so highlights stay small.
    fileprivate static func area(_ s:VectorShape) -> Double {
        var p:[Vec2] = [], at = Vec2.zero, start = at
        for c in s.commands {
            switch c {
            case .move(let v): at = v; start = v
            case .line(let v): p.append(at); at = v
            case .quad(let a,let v): for i in 1...4 { let t = Double(i)/5, u = 1-t; p.append(at*(u*u)+a*(2*t*u)+v*(t*t)) }; at = v
            case .cubic(let a,let b,let v): for i in 1...4 { let t = Double(i)/5, u = 1-t; p.append(at*(u*u*u)+a*(3*u*u*t)+b*(3*u*t*t)+v*(t*t*t)) }; at = v
            case .close: if at != start { p.append(at) }; at = start
            }
        }
        guard p.count >= 3 else { return 0 }; var sum = 0.0
        for i in p.indices { sum += p[i].x*p[(i+1)%p.count].y-p[(i+1)%p.count].x*p[i].y }
        return abs(sum)/2
    }
}


extension DirectorScenery {
    /// Inspect the chosen groups against the whole painted stack, including
    /// foreground cutouts and sheet opacity. A sharp detail can be very
    /// small in stage space, so measure in its own projection. This is a
    /// visibility test, not a score of artistic merit.
    // A large visible field in a window does not imply that the artist's
    // finer marks are visible. Recheck them individually against the rest
    // of the scene. Overpainting *within* the patch is the artist's work.
    private func hiddenInsert(_ group:DirectorInsertDrawing.Placement,plane:Int,plates:[ProductionPiece])
    throws -> DirectorInsertDrawing.Fault? {
        let w=group.window,patch=group.patch
        let allowed=Set(patch.covered ?? [])
        var rows=[Int](),notes=[String](),levels=Set<Int>()
        let fit=w.toLocal
        func local(_ r:Rect) -> [Int] {
            [r.minX*fit.scale+fit.dx,r.minY*fit.scale+fit.dy,
             r.maxX*fit.scale+fit.dx,r.maxY*fit.scale+fit.dy].map { Int($0.rounded()) }
        }
        var slot=group.range.lowerBound
        for (k,line) in patch.paths.enumerated() {
            if line=="KEEP" { slot+=w.slots.count; continue }
            try Task.checkCancellation()
            guard group.range.contains(slot) else { throw DirectorInk.required }
            defer { slot+=1 }
            guard !allowed.contains(k) else { continue }
            let read=Self.readFocus(slot..<(slot+1),in:plane,plates:plates,ignoreSiblings:group.range)
            guard read.samples>=6,read.exposed*2<read.samples,let b=read.covered else { continue }
            rows.append(k)
            if notes.count>=8 { continue }
            let y=Int((b.center.y*fit.scale+fit.dy).rounded())
            levels.insert(max(0,min(1024,y)))
            var value="\(k) 露出 \(read.exposed)/\(read.samples)，被盖区 \(local(b))"
            if let above=read.obstruction,let item=read.stroke,plates[above].ink.indices.contains(item) {
                value+="，遮挡笔画包围盒 \(local(plates[above].ink[item].bounds))"
            }
            notes.append(value)
        }
        guard slot==group.range.upperBound else { throw DirectorInk.required }
        if rows.isEmpty { return nil }
        let open=try Self.openRows(w,positions:levels.sorted(),slots:group.range,plane:plane,plates:plates)
        let reason="按本窗口 paths 从 0 起算（KEEP 占一位），\(rows) 静止时被组外绘画或遮片覆盖过半。位置为 1024 坐标 [左,上,右,下]。" +
            notes.joined(separator:"。")+"。叠好本次所有新图层后，按 [y,可见起点x,终点x,…] 每16单位实测的不透明新笔可见区（只有y表示全挡）：\(open)。检查运动中是否有意露出。可用 offsets 移动成组细节、有意保留时用 covered 确认笔号，或重画此窗口。"
        return .init(id:w.id,reason:reason)
    }

    func requireInsertContrast(_ groups:[Int:[DirectorInsertDrawing.Placement]]) throws {
        let plates=try productionPlates(layers())
        var hidden=[DirectorInsertDrawing.Fault]()
        var seen=0,total=0
        for key in groups.keys.sorted() {
            guard pieces.indices.contains(key),let selected=groups[key],
                  let index=plates.firstIndex(where:{ $0.name==pieces[key].name }) else { throw DirectorInk.required }
            let plate=plates[index]
            for group in selected {
                try Task.checkCancellation()
                let range=group.range
                guard !range.isEmpty,range.lowerBound>=0,range.upperBound<=plate.ink.count else { throw DirectorInk.required }
                if let issue=try hiddenInsert(group,plane:index,plates:plates) { hidden.append(issue) }
                var box=plate.ink[range.lowerBound].bounds
                for slot in range.dropFirst() { box=box.union(plate.ink[slot].bounds) }
                guard !box.isEmpty else { throw DirectorInk.required }
                var areas=[Int:Int]()
                // At most 28 × 28 points, independent of zoom and phone size.
                for y in 0..<28 {
                    for x in 0..<28 {
                        let p=Vec2(box.minX+(Double(x)+0.5)*box.width/28,box.minY+(Double(y)+0.5)*box.height/28)
                        guard let (slot,color)=plate.hit(p),range.contains(slot) else { continue }
                        var weight=color.a*plate.opacity
                        for i in plates.indices where i>index {
                            if let above=plates[i].hit(p) { weight*=1-above.1.a*plates[i].opacity }
                            if weight<0.06 { break }
                        }
                        guard weight>=0.06 else { continue }
                        if let prior=plate.hit(p,excluding:slot) {
                            let distance=max(abs(color.r-prior.1.r),abs(color.g-prior.1.g),abs(color.b-prior.1.b))
                            if distance*weight<0.025 { continue }
                        }
                        areas[slot,default:0]+=1
                    }
                }
                let visible=areas.values.filter { $0>=2 }.count
                seen+=visible
                total+=range.count
            }
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled { print("Online insert readback · \(seen) contrasting contours · \(total) in revised groups") }
        #endif
        if !hidden.isEmpty {
            #if ANIMUSE_GLM_LIVE
            print("Online window exposure · \(hidden.count) groups with local strokes behind external paint")
            #endif
            throw DirectionFailure("请复核特写笔画在布景合成后的遮挡关系。",redraw:.insertGroups(hidden))
        }
        // An edit which is imperceptible at rest may still be exposed by
        // movement later. The shot-based focus gate tests those poses.
        let moving=pieces.contains(where:{ $0.movement != nil })
        if !moving,seen<min(3,total) {
            throw DirectionFailure("特写精绘在合成后只剩 \(seen) 笔可辨。请检查前后覆盖关系和局部明暗，优先画清主体。")
        }
    }
}
