import Foundation

/// Local cut-outs use stage units, relative to the contact between feet and ground.
/// The third field of every path is an SVG contour, never markup from a provider.
struct DirectorPart {
    let joint:String
    let pivot:Vec2
    let art:VectorArt
    struct Limb {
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
    let limb:Limb?
    /// A flexible strip has the same geometric skin gates as a limb, but is
    /// never a candidate for hand, foot, contact or reach solvers.
    struct Trail {
        let chain:Limb
        let flex:Int
        var mirrored:Self { Self(chain:chain.mirrored,flex:flex) }
    }
    let trail:Trail?
    var skinChain:Limb? { limb ?? trail?.chain }
    // Two authored torso contact landmarks, upper then lower.
    let embrace:[Vec2]?
    private init(joint:String, pivot:Vec2, art:VectorArt,limb:Limb? = nil,trail:Trail? = nil,embrace:[Vec2]? = nil) {
        self.joint = joint; self.pivot = pivot; self.art = art; self.limb = limb; self.trail = trail; self.embrace = embrace
    }
    func withLimb(_ limb:Limb) -> Self {
        Self(joint:joint,pivot:pivot,art:art,limb:limb,trail:trail,embrace:embrace)
    }
    func withTrail(_ trail:Trail) -> Self {
        Self(joint:joint,pivot:pivot,art:art,limb:limb,trail:trail,embrace:embrace)
    }
    func withEmbrace(_ points:[Vec2]) -> Self {
        Self(joint:joint,pivot:pivot,art:art,limb:limb,trail:trail,embrace:points)
    }
    static func validEmbrace(_ points:[Vec2],in bounds:Rect) -> Bool {
        points.count == 2 && points.allSatisfy { $0.x.isFinite && $0.y.isFinite && bounds.contains($0) } &&
            points[1].y-points[0].y>=12
    }
    func lookingLeft() -> Self {
        Self(joint:joint, pivot:Vec2(-pivot.x,pivot.y), art:art.transformed(by:.scale(-1,1)),
             limb:limb?.mirrored,trail:trail?.mirrored,embrace:embrace?.map { Vec2(-$0.x,$0.y) })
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
            if parts.count == 2 { svg += "<path fill='#\(parts[0])' d='\(parts[1])'/>" }
        }
        art = VectorArt(shapes:SVGParser.parse(svg+"</svg>").shapes)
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
        let part:String
        let x:Int
        let y:Int
        let paths:[String]
        // Optional elbow/knee, wrist/ankle, and palm/toe endpoint in absolute art coordinates.
        let limb:[Int]?
        var embrace:[Int]? = nil
        struct Trail:Decodable {
            let points:[Int]
            let flex:Int
        }
        var trail:Trail? = nil
    }
    var pieces:[Piece]

    static let instructions = """
    Draw ONE original detailed full-body layered vector character, 3/4 profile facing the requested direction. JSON only.
    {"pieces":[{"part":"躯干","x":0,"y":-210,"paths":["223344 M -80 -340 L 70 -340 L 50 -160 L -45 -160 Z"]}]}
    Use 4-9 articulated pieces in painter order. Unique part names from 远腿,远臂,尾,躯干,头,近腿,近臂,衣带,饰物. Include at least 躯干 and 头. Use x,y as the rotation pivot at the attachment joint, inside the bounds of that piece's own contours. Do not put the pivot on a different piece or outside the artwork. ALL path coordinates absolute world units: horizontal -240..240 centered at 0, top -520, feet y=0, y grows down. Overlap joints. For each arm or leg you can accurately articulate, include a piece-level "limb":[hingeX,hingeY,tipX,tipY] (elbow/wrist or knee/ankle), integers inside that part's own bounds. Draw a nearly extended bind pose with both segments at least 8 units long and no backward fold. For a biped that crouches or walks, prefer explicitly articulated near and far legs with six limb integers (knee, ankle, toe), aligned ground contacts and naturally bent knee direction. Do not invent landmarks on unsupported anatomy. For an independently articulated hand or foot, optionally append two integers endX,endY to limb (six integers total), the palm or toe endpoint inside the same piece. Its segment must be at least 8 units long, not fold backwards, and the two hinge transitions must be distinct. A right-angle ankle is allowed. Use four integers if unsure; never invent a hand or foot. Omit the field when the anatomy is uncertain or the piece is not an arm/leg. Do not invent joints. For an embrace-ready character, include six limb integers on BOTH arms and optionally a torso-only "embrace":[upperX,upperY,lowerX,lowerY] with two actual contact landmarks on the facing-side upper and lower torso inside its contours, separated vertically by at least 12 units. Omit if uncertain. Draw 14-48 layered solid contours, rich rim lights, eyes, silhouette, joints and shadows. Each path string: 6 hex digits, space, then M x y followed by L x y, Q cx cy x y or C cx cy cx cy x y, finish Z. Integers only separated by spaces. No other markup.
    On a separate 衣带 (loose scarf/ribbon) or 尾 (tail) only, optionally add "trail":{"points":[bendX,bendY,tipX,tipY],"flex":60}. Use 4 integers for two segments or 6 for three (bend1, bend2, tip), root at x,y. Same bounds, length and no-fold rules as limb. flex is integer 1 (stiff) to 100 (loose). Never combine trail with limb or embrace. Omit if uncertain.
    """
    /// Only requested for a speaking lead, in the very same drawing request.
    /// A planner may supply vector artwork, never the line/voice or permission.
    struct Speaking: Decodable {
        let pieces: [Piece]
        let mouths: [[String]]
        private let faceInk: [Int]?
        private let pupilInk: Int?
        private enum CodingKeys: String, CodingKey { case pieces, mouths, faceInk, pupilInk }
        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy:CodingKeys.self)
            pieces = try box.decode([Piece].self,forKey:.pieces)
            mouths = try box.decode([[String]].self,forKey:.mouths)
            // A missing or malformed hint must not trigger another art
            // request or invalidate otherwise usable legacy artwork.
            faceInk = try? box.decode([Int].self,forKey:.faceInk)
            pupilInk = try? box.decode(Int.self,forKey:.pupilInk)
        }
        static let instructions = """
        Leave the mouth out of the head artwork. Add a second top-level JSON field named "mouths".
        This is an array of FOUR arrays of 1-4 path strings each, in order closed, slight, open, wide.
        Use the same path grammar and absolute stage coordinates as pieces. All four mouth poses
        must share a center inside the head, at least 4 units wide, increasing positive heights,
        smaller than 65% head width and 40% head height. No words, audio or unrequested fields.
        """
        static let actingInstructions = """
        Optional third top-level field for an editable profile: "faceInk":[E,B].
        The last E+B paths of 头 must then be ONE complete visible eye (E=1-5 contours,
        including pupil and glint), then its eyebrow (B=1-2). Place both entirely
        inside the face above all mouths. Omit faceInk for any other design.
        For editable gaze, prefer "faceInk":[4,1],"pupilInk":2 (outline, convex eye white,
        iris, glint, then brow). Optional top-level pupilInk counts the final 1-3 eye
        contours moving together. Keep all their anchors and handles several units
        inside the immediately preceding convex eye white. Omit pupilInk if unsure.
        """

        struct Guide {
            let eyes: Int
            let brows: Int
            var pupilInk: Int? = nil
        }

        /// An inscribed polygon, NOT a bounding-box clip. Split each Bezier
        /// twice by de Casteljau; the subarc's handles must remain outside
        /// its chord. Thus it can be continuously replaced by the chord
        /// without crossing any interior point. Test every vertex against
        /// every chord as a convexity + winding guard, including reflections.
        struct PupilTravel {
            let firstShape:Int
            let radius:Double

            init?(art:VectorArt, count:Int) {
                guard (1...3).contains(count), count < art.shapes.count else { return nil }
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
                for command in socket.dropFirst().dropLast() {
                    switch command {
                    case .line(let p): arcs.append([cursor,p]); cursor = p
                    case .quad(let c,let p): split([cursor,c,p],2); cursor = p
                    case .cubic(let a,let b,let p): split([cursor,a,b,p],2); cursor = p
                    default: return nil
                    }
                }
                if cursor != origin { arcs.append([cursor,origin]) }
                let ring = arcs.map { $0[0] }
                guard ring.count >= 3, Set(ring).count == ring.count else { return nil }
                let centre = ring.reduce(Vec2.zero,+)/Double(ring.count)
                let bounds = Rect.bounding(points:ring)
                var travel = min(6,bounds.width*0.14,bounds.height*0.18)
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
                    for point in moving {
                        // Keep the authored outline inside too, not just
                        // the pupil/highlight's fill and control points.
                        let shape = art.shapes[first+point.ref.shape]
                        guard shape.strokeHex == nil || shape.strokeWidth == 0 else { return nil }
                        travel = min(travel,(point.position-a).dot(inward)-0.5)
                    }
                    guard travel >= 0.5 else { return nil }
                }
                firstShape = first
                radius = travel
            }
        }

        /// Never guess anatomy from an artist's colours. Split only a
        /// declared contiguous tail, with all other painter order preserved.
        private func guide(_ shapes:[VectorShape], mouths:Rect) -> Guide? {
            guard let counts = faceInk, counts.count == 2, (1...5).contains(counts[0]),
                  (1...2).contains(counts[1]), shapes.count > counts[0]+counts[1] else { return nil }
            let eye = VectorArt(shapes:Array(shapes.dropLast(counts[1]).suffix(counts[0]))).bounds
            let brow = VectorArt(shapes:Array(shapes.suffix(counts[1]))).bounds
            let head = VectorArt(shapes:Array(shapes.dropLast(counts[0]+counts[1]))).bounds
            let all = eye.union(brow).union(mouths)
            guard !head.isEmpty, !eye.isEmpty, !brow.isEmpty,
                  head.contains(Vec2(all.minX,all.minY)), head.contains(Vec2(all.maxX,all.maxY)),
                  eye.width >= 3, eye.height >= 3, eye.width <= head.width*0.42, eye.height <= head.height*0.4,
                  brow.width <= head.width*0.55, brow.height <= head.height*0.22,
                  abs(brow.center.x-eye.center.x) <= max(eye.width,brow.width)*0.6,
                  brow.maxY <= eye.minY, eye.maxY < mouths.minY else { return nil }
            let pupil = pupilInk.flatMap { (1...3).contains($0) && $0 < counts[0] ? $0 : nil }
            return Guide(eyes:counts[0],brows:counts[1],pupilInk:pupil)
        }

        func checked() throws -> (parts:[DirectorPart],poses:[[VectorShape]],guide:Guide?) {
            let parts = try DirectorDrawing(pieces:pieces).parts()
            let bad = DirectionFailure("请绘制 4 个在头部范围内、位置一致且高度递增的口型。")
            guard mouths.count == 4, let ink = parts.first(where:{ $0.joint == "头" })?.art else { throw bad }
            let head = ink.bounds
            var poses: [[VectorShape]] = []
            var origin: Vec2?
            var prior = 0.0
            for paths in mouths {
                guard (1...4).contains(paths.count), paths.allSatisfy(DirectorDrawing.validContour) else { throw bad }
                let art = DirectorPart("口型",0,0,paths.joined(separator:"\n")).art
                let box = art.bounds
                guard art.shapes.count == paths.count, box.width >= 4, box.width <= head.width*0.65,
                      box.height > prior, box.height <= head.height*0.4,
                      head.contains(Vec2(box.minX,box.minY)), head.contains(Vec2(box.maxX,box.maxY)) else { throw bad }
                if let origin {
                    guard abs(box.center.x-origin.x) <= head.width*0.1,
                          abs(box.center.y-origin.y) <= head.height*0.12 else { throw bad }
                } else { origin = box.center }
                prior = box.height
                poses.append(art.shapes)
            }
            return (parts,poses,guide(ink.shapes,mouths:VectorArt(shapes:poses.flatMap { $0 }).bounds))
        }
    }

    private static func validContour(_ d:String) -> Bool {
        guard d.utf8.count <= 650, d.range(of:#"^[A-Fa-f0-9]{6} M -?[0-9]{1,3} -?[0-9]{1,3}( (L( -?[0-9]{1,3}){2}|Q( -?[0-9]{1,3}){4}|C( -?[0-9]{1,3}){6})){2,30} Z$"#,options:.regularExpression) != nil else { return false }
        let nums = d.split(separator:" ").dropFirst().compactMap { Int($0) }
        for (i,v) in nums.enumerated() where !(i%2 == 0 ? -240...240 : -520...0).contains(v) { return false }
        return true
    }

    func parts() throws -> [DirectorPart] {
        let joints = Set(pieces.map(\.part))
        let n = pieces.reduce(0){ $0+$1.paths.count }
        let bad = DirectionFailure("角色图形不完整。需要头、躯干和至少 14 条有效轮廓，请重绘或用本地素材。")
        guard (4...9).contains(pieces.count), (14...48).contains(n), joints.count == pieces.count,
              joints.isSubset(of:["远腿","远臂","尾","躯干","头","近腿","近臂","衣带","饰物"]),
              joints.contains("头"),joints.contains("躯干") else { throw bad }
        var result:[DirectorPart] = []
        for p in pieces {
            guard (-240...240).contains(p.x),(-520...0).contains(p.y),!p.paths.isEmpty else { throw bad }
            guard p.paths.allSatisfy(Self.validContour) else { throw bad }
            let part = DirectorPart(p.part,Double(p.x),Double(p.y),p.paths.joined(separator:"\n"))
            let bounds = part.art.bounds
            guard part.art.shapes.count == p.paths.count, !bounds.isEmpty else { throw bad }
            // The provider's joint coordinates must be checked against its
            // actual parsed art, not only against the global stage rectangle.
            // An out-of-part pivot produces detached-looking rotation arcs.
            // Reject and let the existing validated drawing request retry;
            // guessing a pivot from the centre would invent anatomy.
            guard bounds.contains(part.pivot) else {
                throw DirectionFailure("角色部件「\(p.part)」的旋转轴不在该部件原画范围内。请将轴点放在部件与相邻关节的连接位置后重绘。")
            }
            if let points = p.embrace {
                guard p.part == "躯干",points.count == 4,p.limb == nil,p.trail == nil,
                      points.enumerated().allSatisfy({ i,v in (i%2 == 0 ? -240...240 : -520...0).contains(v) }) else {
                    throw DirectionFailure("拥抱接触标记必须是躯干的四个整数坐标。")
                }
                let marks = [Vec2(Double(points[0]),Double(points[1])),Vec2(Double(points[2]),Double(points[3]))]
                guard DirectorPart.validEmbrace(marks,in:bounds) else {
                    throw DirectionFailure("拥抱标记必须位于躯干范围内且上下分开至少 12 像素。")
                }
                result.append(part.withEmbrace(marks))
                continue
            }
            if let coordinates = p.limb ?? p.trail?.points {
                let isTrail = p.trail != nil
                let labels = isTrail ? ["尾","衣带"] : ["近臂","远臂","近腿","远腿"]
                let badChain = DirectionFailure(isTrail
                    ? "原画衣带或尾的 trail 需要 4 或 6 个自身范围内的坐标、各段至少 8 单位且不反折，flex 为 1–100 的整数，不得与 limb 混用。"
                    : "原画肢体关节描述无效，请修正或省略 limb。")
                guard labels.contains(p.part), !isTrail || p.limb == nil,
                      (1...100).contains(p.trail?.flex ?? 1), [4,6].contains(coordinates.count),
                      coordinates.enumerated().allSatisfy({ i,v in
                          (i%2 == 0 ? -240...240 : -520...0).contains(v)
                      }) else {
                    throw badChain
                }
                let limb = DirectorPart.Limb(hinge:Vec2(Double(coordinates[0]),Double(coordinates[1])),
                                            tip:Vec2(Double(coordinates[2]),Double(coordinates[3])),
                                            end:coordinates.count == 6 ? Vec2(Double(coordinates[4]),Double(coordinates[5])) : nil)
                guard limb.valid(from:part.pivot,in:bounds) else {
                    if isTrail { throw badChain }
                    throw DirectionFailure("原画「\(p.part)」的肘膝、腕踝及可选手掌脚掌端点必须在自身范围内且形成有效的骨链。")
                }
                if let trail = p.trail {
                    result.append(part.withTrail(.init(chain:limb,flex:trail.flex)))
                } else {
                    result.append(part.withLimb(limb))
                }
            } else {
                result.append(part)
            }
        }
        let b = VectorArt(shapes:result.flatMap { $0.art.shapes }).bounds
        guard b.height >= 250,b.width >= 80,b.maxY >= -36 else { throw bad }
        return result
    }
}

enum DirectorArt {
    static var hero:[DirectorPart] { [
        DirectorPart("远腿",14,-203,"""
        101D31 M-34 -217 L53 -211 L125 -145 L111 -99 L146 -22 L198 -12 Q213 0 183 0 L108 0 L71 -100 L-14 -132 Z
        2F5360 M12 -183 L64 -193 L115 -144 L79 -110 L80 -140 Z
        718582 M93 -98 L116 -105 L133 -54 L105 -62 Z
        D6BC85 M96 -84 L119 -97 L124 -86 Z M103 -68 L125 -80 L130 -70 Z
        """),
        DirectorPart("远臂",30,-348,"""
        102233 M-5 -358 Q50 -392 77 -342 L118 -292 L184 -352 L212 -318 L133 -229 L32 -273 Z
        406171 M38 -365 L104 -294 L74 -268 L84 -298 Z
        A4462D M123 -293 L174 -340 L194 -315 L141 -266 Z
        E3B96B M131 -301 L153 -271 L146 -265 Z M164 -332 L188 -304 L184 -299 Z
        D88954 M171 -350 L181 -376 L211 -381 L225 -356 L219 -332 L196 -317 Z
        FFD999 M177 -358 L185 -373 L208 -374 L219 -358 L207 -364 Z
        7F382A M198 -351 L222 -359 L209 -343 L198 -346 L182 -332 Z
        """),
        DirectorPart("近腿",-15,-207,"""
        162739 M-63 -241 L47 -218 L-56 -109 L-95 -98 L-155 -25 L-114 -12 Q-96 0 -126 0 L-213 0 L-210 -23 L-143 -132 L-118 -181 Z
        35516A M-82 -195 L-21 -200 L-60 -130 L-105 -111 L-88 -145 L-136 -126 Z
        537581 M-23 -199 L-64 -152 L-116 -131 L-72 -163 Z
        879289 M-146 -123 L-105 -97 L-156 -42 L-177 -63 Z
        DFC895 M-148 -117 L-117 -88 L-126 -78 Z M-157 -100 L-133 -72 L-141 -66 Z M-165 -84 L-146 -55 L-151 -50 Z
        78402B M-209 -26 L-171 -40 L-157 -24 L-192 -28 Z
        """),
        DirectorPart("躯干",0,-212,"""
        101F31 M-86 -347 Q-46 -384 33 -387 L87 -304 L56 -218 L103 -164 L60 -137 L11 -169 L-45 -154 L-173 -124 L-103 -209 L-76 -236 Z
        28506A M-70 -344 L-17 -372 L38 -340 L60 -301 L20 -219 L-99 -189 L-68 -248 Z
        477484 M-64 -312 L-17 -369 L-12 -314 L35 -252 L-47 -290 Z M-81 -204 L-40 -192 L-132 -146 Z
        D8905E M-14 -397 L36 -414 L54 -330 L42 -293 L-20 -363 Z
        F7D593 M35 -384 L46 -380 L72 -333 L51 -298 Z
        141A27 M-41 -373 L-21 -387 L48 -298 L74 -342 L85 -316 L44 -242 Z
        C8C7A4 M-53 -368 L-33 -374 L49 -277 L82 -331 L84 -312 L47 -256 Z
        0B1827 M-68 -288 L-25 -270 L23 -245 L-38 -254 Z M-53 -211 L-33 -212 L-101 -150 Z
        922E23 M-77 -254 L49 -232 L58 -204 L-82 -219 Z
        E85A2C M-77 -252 L47 -230 L39 -222 L-53 -234 L-85 -224 Z
        FFD47C M20 -237 L50 -231 L50 -209 L17 -213 Z
        673329 M26 -230 L43 -228 L43 -218 L25 -221 Z
        """),
        DirectorPart("衣带",-56,-234,"""
        B93827 M-64 -245 Q-143 -250 -168 -211 Q-220 -166 -301 -201 Q-216 -135 -139 -194 L-63 -220 Z
        F56B35 M-63 -242 Q-137 -229 -183 -202 Q-129 -246 -104 -241 Z
        7C2328 M-78 -236 Q-180 -222 -239 -269 Q-181 -191 -63 -224 Z
        """),
        DirectorPart("头",9,-387,"""
        101623 M-49 -457 Q-100 -494 -70 -526 Q-19 -563 0 -511 Q38 -514 63 -481 L57 -444 L4 -394 L-88 -366 L-44 -410 L-102 -394 Z
        344254 M-64 -513 Q-33 -540 -14 -512 L-48 -513 L-57 -484 Z M-48 -470 Q-18 -528 42 -485 L-6 -486 Z
        BC643D M-25 -464 L53 -472 L62 -434 L81 -415 L66 -412 L53 -376 L10 -384 L-12 -411 Z
        EAA363 M-4 -464 L52 -468 L62 -431 L75 -416 L52 -415 L27 -394 L3 -408 Z
        FFD194 M32 -455 L57 -450 L60 -432 L76 -416 L55 -420 L48 -431 L23 -421 Z
        131925 M-39 -473 L3 -460 L14 -413 L-1 -419 L-15 -400 Z M12 -451 L57 -439 L49 -432 L25 -435 Z
        FBE9BA M27 -435 L52 -431 L44 -425 Z
        211A23 M43 -433 L50 -433 L46 -425 L42 -427 Z M35 -400 L66 -405 L56 -399 Z M7 -404 L28 -393 L51 -390 L60 -397 L55 -372 L20 -381 Z
        EBA265 M-6 -440 Q-28 -454 -16 -428 L-4 -418 Z
        C73925 M-59 -479 L55 -487 L66 -471 L-39 -451 L-84 -469 Z
        FF8440 M-53 -475 L52 -485 L63 -479 L-21 -469 Z
        """),
        DirectorPart("飘带",-39,-466,"""
        D34429 M-34 -479 Q-112 -453 -146 -468 Q-198 -485 -242 -443 Q-191 -462 -157 -449 Q-100 -431 -36 -462 Z
        FDA04A M-62 -465 Q-106 -452 -150 -465 Q-115 -444 -62 -465 Z
        """),
        DirectorPart("近臂",-46,-340,"""
        122437 M-15 -348 Q-56 -395 -95 -333 L-146 -261 L-117 -217 L-39 -249 L-26 -286 L-78 -278 Z
        3A6579 M-42 -362 Q-83 -371 -107 -302 L-132 -264 L-96 -271 L-74 -325 Z
        628B90 M-47 -361 L-80 -345 L-103 -315 L-82 -350 Z
        A8AC98 M-132 -274 L-83 -288 L-66 -253 L-122 -229 Z
        654434 M-122 -269 L-77 -284 L-59 -258 L-103 -235 Z
        E6BE78 M-108 -276 L-94 -243 L-89 -244 Z M-87 -282 L-76 -251 L-69 -254 Z
        B45F36 M-79 -285 L-55 -310 L-26 -308 L-14 -287 L-36 -260 L-65 -256 Z
        F5AA66 M-78 -288 L-54 -310 L-31 -307 L-25 -294 L-47 -298 L-63 -279 Z
        """)
    ] }

    static var tiger:[DirectorPart] { [
        DirectorPart("尾",169,-205,"""
        23222A M135 -210 C288 -189 249 -391 365 -337 Q409 -312 379 -284 Q368 -334 325 -313 C260 -284 318 -156 143 -174 Z
        E58B38 M153 -205 Q243 -205 251 -260 L274 -250 Q253 -170 158 -180 Z M261 -283 Q272 -320 304 -335 L313 -313 L276 -277 Z
        """),
        DirectorPart("远腿",130,-190,"""
        522D29 M87 -217 L187 -202 L152 -114 L203 -75 L205 -4 L118 -4 Q105 -25 163 -34 L163 -53 L81 -91 Z
        A95027 M106 -183 L167 -164 L132 -107 L186 -73 L148 -76 L97 -96 Z
        E2AF74 M188 -25 L201 -4 L121 -4 L134 -22 Z
        """),
        DirectorPart("远臂",-120,-178,"""
        712F22 M-100 -219 L-69 -132 L-133 -91 L-210 -20 L-213 -6 L-309 -6 Q-305 -31 -239 -40 L-183 -136 L-172 -217 Z
        1D1E26 M-205 -99 L-151 -86 L-192 -116 Z M-219 -72 L-181 -71 L-211 -89 Z
        E0B781 M-246 -36 L-213 -24 L-214 -5 L-304 -5 Q-300 -29 -246 -36 Z
        """),
        DirectorPart("躯干",0,-174,"""
        261B22 M-214 -206 Q-194 -316 -98 -294 Q35 -255 124 -292 Q222 -288 217 -203 L183 -124 L77 -117 Q-42 -51 -164 -110 Z
        D76824 M-199 -224 Q-176 -307 -101 -289 Q17 -257 116 -285 Q201 -291 207 -209 L157 -137 L110 -142 Q-5 -69 -153 -115 Z
        F39B35 M-190 -242 Q-139 -311 -58 -273 L53 -267 L121 -283 L181 -268 L116 -234 L59 -238 L-17 -184 L-108 -221 Z
        FFC354 M-163 -272 Q-132 -306 -70 -277 L4 -264 L-102 -272 Z
        F2D69F M-166 -173 Q-36 -90 72 -147 L155 -173 L128 -131 Q-10 -70 -138 -111 Z
        20212B M-133 -292 Q-90 -255 -118 -183 L-114 -248 L-163 -284 Z M-85 -290 Q-43 -251 -87 -217 L-67 -252 Z M-46 -277 L-10 -272 L-21 -221 L-67 -174 L-38 -230 Z M6 -273 L34 -271 L21 -224 L37 -193 L6 -219 Z M53 -274 L83 -281 L57 -243 L52 -196 L37 -232 Z M104 -287 L135 -288 L101 -253 L85 -225 Z M-39 -107 Q-56 -136 -18 -172 L-27 -138 L-9 -100 Z M36 -107 L25 -150 L71 -184 L47 -139 Z
        """),
        DirectorPart("近腿",143,-212,"""
        2B2024 M117 -255 Q214 -277 211 -183 L168 -109 L226 -80 L258 -5 L151 -1 Q147 -24 202 -32 L179 -60 L86 -93 L72 -182 Z
        CC5C20 M121 -253 Q200 -263 204 -193 L157 -110 L218 -74 L239 -28 L205 -26 L186 -65 L93 -100 L80 -181 Z
        F39431 M147 -250 Q209 -227 165 -161 L139 -122 L193 -78 L108 -108 L90 -175 Z
        22202A M183 -245 L198 -224 L124 -193 L146 -223 Z M203 -201 L201 -180 L135 -160 Z M184 -154 L171 -134 L140 -135 Z M174 -97 L217 -77 L191 -77 Z M220 -65 L227 -48 L186 -64 Z
        F9DEAB M205 -34 Q238 -45 245 -20 L250 -5 L157 -5 Q155 -25 205 -34 Z
        472722 M173 -3 L184 -17 L184 -3 Z M193 -4 L200 -21 L203 -4 Z
        """),
        DirectorPart("近臂",-103,-187,"""
        241C23 M-162 -214 Q-88 -283 -53 -189 L-78 -108 L-47 -26 L-49 -1 L-171 -1 Q-179 -22 -113 -35 L-155 -103 Z
        E17A28 M-156 -205 Q-87 -272 -62 -192 L-88 -111 L-52 -32 L-103 -25 L-147 -105 Z
        F9AD40 M-106 -226 Q-72 -206 -85 -180 L-113 -114 L-79 -39 L-104 -35 L-135 -113 Z
        20202A M-143 -200 L-85 -182 L-151 -177 Z M-144 -151 L-95 -136 L-147 -133 Z M-86 -121 L-93 -96 L-134 -105 Z M-132 -78 L-81 -75 L-124 -62 Z
        F8DB9A M-112 -43 L-53 -36 L-53 -6 L-168 -6 Q-167 -27 -123 -31 Z
        55362A M-149 -5 L-136 -20 L-137 -5 Z M-125 -5 L-117 -21 L-115 -5 Z
        """),
        DirectorPart("头",-157,-233,"""
        1C1D27 M-261 -282 Q-280 -341 -229 -327 L-207 -302 L-172 -304 Q-112 -362 -116 -279 L-95 -231 L-117 -223 L-94 -183 L-131 -190 L-153 -131 L-190 -151 L-230 -140 L-291 -184 L-275 -233 Z
        EB802A M-262 -257 Q-240 -322 -175 -295 L-136 -314 L-151 -270 L-119 -243 L-151 -244 L-122 -206 L-178 -155 L-256 -188 Z
        F6B642 M-251 -267 Q-232 -305 -188 -292 L-161 -260 L-196 -216 L-239 -211 Z
        FFE3AC M-254 -245 L-225 -221 L-169 -265 L-188 -231 L-138 -235 L-165 -206 L-131 -206 L-173 -153 L-213 -164 L-235 -143 L-295 -187 Z
        1F1D24 M-251 -282 L-183 -269 L-218 -265 L-205 -244 L-231 -266 Z M-221 -303 L-198 -268 L-208 -292 L-180 -287 L-169 -275 L-174 -298 Z M-151 -280 L-117 -310 L-126 -279 Z M-211 -225 L-157 -259 L-177 -231 L-199 -215 Z M-173 -223 L-123 -245 L-146 -219 Z M-172 -201 L-123 -217 L-153 -194 Z M-249 -250 L-265 -257 L-267 -230 L-252 -222 Z
        FFC549 M-202 -225 L-179 -236 L-190 -222 Z
        161721 M-194 -229 L-188 -233 L-189 -220 Z M-289 -206 L-253 -198 L-275 -181 L-295 -190 Z M-274 -181 Q-243 -177 -218 -193 L-234 -155 L-260 -163 Z
        FFF2D6 M-262 -177 L-247 -177 L-254 -149 Z M-239 -179 L-228 -186 L-239 -162 Z
        9B432B M-254 -224 L-234 -248 L-207 -216 L-228 -190 L-262 -201 Z
        40282A M-235 -201 L-152 -187 L-225 -196 Z M-226 -189 L-158 -160 L-221 -185 Z
        """)
    ] }
}


/// A model-authored set rendered as ordinary editable native vector layers.
/// No lookup by stock theme name and no substitution on invalid output.
struct DirectorScenery: Decodable, Sendable {
    struct Piece: Decodable, Sendable {
        struct Light: Decodable, Sendable {
            let path: Int
            let to: String
            let angle: Int
        }
        let name: String
        let paths: [String]
        var foreground: Bool? = nil
        var lights: [Light]? = nil
    }
    let background: String
    let pieces: [Piece]

    static let instructions = """
    Draw one ORIGINAL production background for the supplied story and location. Return strict JSON only.
    {"background":"334455","pieces":[{"name":"distant architecture","paths":["8899AA M 0 0 L 1920 0 L 1920 450 L 0 450 Z"]}]}
    Use 3-12 named editable depth layers in painter order (far to near), 2-20 closed colored contours per layer, 12-100 total. Canvas 1920x1080, y down, actor floor near y=790. Compose story-specific architecture, terrain, props, depth, lighting and shadows; do not include actors, captions or generic placeholder objects. Use distinct silhouettes and rich lighting. Keep the actor area clear. For directional shading on an existing contour, optional piece field "lights":[{"path":0,"to":"334455","angle":90}] adds a native gradient to the zero-based contour. Use at most eight per piece, distinct path indices, 0–360 degrees. Optional "foreground":true on at most two pieces places small edge framing or low foreground silhouettes in front of actors. Do not cover faces or the main action; foreground must be narrow at one side or low along the bottom. All other pieces are behind actors. Each path: six hex digits (no #), space, M x y followed by L x y, Q cx cy x y or C cx cy cx cy x y, finish Z. Integers only, coordinate bounds x -300...2220 y -300...1380. No SVG markup or external resources. The background color fills the whole stage.
    """
    static func input(name:String,brief:String,board:DirectorBoard) -> String {
        "Location: \(name)\nShared art direction: \(board.sharedArtDirection)\nStory data: \(brief)\nShots: " + board.shots.map(\.beat).joined(separator:" / ")
    }

    private static func validContour(_ value:String) -> Bool {
        guard value.utf8.count <= 1200,
              value.range(of:#"^[A-Fa-f0-9]{6} M -?[0-9]{1,4} -?[0-9]{1,4}( (L( -?[0-9]{1,4}){2}|Q( -?[0-9]{1,4}){4}|C( -?[0-9]{1,4}){6})){2,48} Z$"#,options:.regularExpression) != nil else { return false }
        let values = value.split(separator:" ").dropFirst().compactMap { Int($0) }
        return values.enumerated().allSatisfy { entry in
            (entry.offset%2 == 0 ? -300...2220 : -300...1380).contains(entry.element)
        }
    }

    func layers() throws -> [Layer] {
        let invalid = DirectionFailure("AI 原创场景未通过图层、路径或画幅检查；未使用内置场景替代。")
        guard background.range(of:#"^[A-Fa-f0-9]{6}$"#,options:.regularExpression) != nil,
              (3...12).contains(pieces.count), Set(pieces.map(\.name)).count == pieces.count,
              pieces.filter({ $0.foreground == true }).count <= 2,
              (12...100).contains(pieces.reduce(0) { $0+$1.paths.count }) else { throw invalid }
        let sky = VectorShape(fillHex:"#"+background,commands:Shapes.rect(Rect(minX:-300,minY:-300,maxX:2220,maxY:1380)))
        var result = [DirectorStage.vector("原创底色",[sky],-900)]
        for (index,piece) in pieces.enumerated() {
            try Task.checkCancellation()
            guard !piece.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, piece.name.count <= 48,
                  piece.name.rangeOfCharacter(from:.controlCharacters) == nil,
                  (2...20).contains(piece.paths.count), piece.paths.allSatisfy(Self.validContour) else { throw invalid }
            let art = DirectorPart(piece.name,0,0,piece.paths.joined(separator:"\n")).art
            guard art.shapes.count == piece.paths.count, !art.bounds.isEmpty else { throw invalid }
            var shapes = art.shapes
            let lights = piece.lights ?? []
            guard lights.count <= 8, Set(lights.map(\.path)).count == lights.count else { throw invalid }
            for light in lights {
                guard shapes.indices.contains(light.path), (0...360).contains(light.angle),
                      light.to.range(of:#"^[A-Fa-f0-9]{6}$"#,options:.regularExpression) != nil else { throw invalid }
                shapes[light.path].gradient = Gradient(fromHex:shapes[light.path].fillHex,toHex:"#"+light.to,angleDeg:Double(light.angle))
            }
            let foreground = piece.foreground == true
            if foreground {
                let bounds = art.bounds
                guard (bounds.maxX <= 400 || bounds.minX >= 1520 || bounds.minY >= 900) else { throw invalid }
            }
            var layer = DirectorStage.vector(piece.name,shapes,foreground ? 400+index : -899+index)
            layer.tags.append("film-original-set")
            if foreground { layer.tags.append("film-original-foreground") }
            result.append(layer)
        }
        return result
    }
}


/// A separately commissioned prop, not a lookup into the stock art library.
/// Closed contours remain native vector paths and use the existing contact solver.
struct DirectorPropDrawing: Decodable, Sendable {
    let paths: [String]

    static let instructions = """
    Create ONE original animation prop described in the input. Return JSON only: {"paths":["AABBCC M -100 -60 L 100 -60 L 100 60 L -100 60 Z"]}.
    Draw 4-24 closed solid-color contours, absolute integer coordinates -240...240 on both axes, with the silhouette centered at (0,0). Make the object identifiable, with accurate shape, coherent lighting and details. No text, backdrop, actor or external file. For a crate used by two actors, include a continuous rectangular solid silhouette and two reachable side-centre contact faces; no protrusions or disconnected accessories. Each contour uses six hex digits then M x y followed by L x y, Q cx cy x y or C cx cy cx cy x y, ending Z.
    """
    static func input(name:String,brief:String,board:DirectorBoard) -> String {
        let beats = board.shots.filter { $0.prop == name }.map(\.beat).joined(separator:" / ")
        return "Object: \(name)\nDesign: \(board.propDesigns?[name] ?? name)\nShared art direction: \(board.sharedArtDirection)\nStory data: \(brief)\nRelevant shots: \(beats)"
    }
    func art() throws -> VectorArt {
        let bad = DirectionFailure("原创道具未通过轮廓和尺寸检查，未使用预设替代。")
        guard (4...24).contains(paths.count) else { throw bad }
        for path in paths {
            try Task.checkCancellation()
            guard path.utf8.count <= 900,
                  path.range(of:#"^[A-Fa-f0-9]{6} M -?[0-9]{1,3} -?[0-9]{1,3}( (L( -?[0-9]{1,3}){2}|Q( -?[0-9]{1,3}){4}|C( -?[0-9]{1,3}){6})){2,36} Z$"#,options:.regularExpression) != nil,
                  path.split(separator:" ").dropFirst().compactMap({ Int($0) }).allSatisfy({ (-240...240).contains($0) })
            else { throw bad }
        }
        let art = DirectorPart("prop",0,0,paths.joined(separator:"\n")).art
        let b = art.bounds
        guard art.shapes.count == paths.count, !b.isEmpty, b.width >= 24, b.height >= 12,
              abs(b.center.x) <= 60, abs(b.center.y) <= 60 else { throw bad }
        return art
    }
}
