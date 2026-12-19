import Foundation

/// Local cut-outs use stage units, relative to the contact between feet and ground.
/// The third field of every path is an SVG contour, never markup from a provider.
struct DirectorPart: Codable {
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
    let limb:Limb?
    /// A flexible strip has the same geometric skin gates as a limb, but is
    /// never a candidate for hand, foot, contact or reach solvers.
    struct Trail: Codable {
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

        struct Guide: Codable {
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

/// A model-authored set rendered as ordinary editable native vector layers.
/// No lookup by stock theme name and no substitution on invalid output.
struct DirectorScenery: Codable, Sendable {
    struct Piece: Codable, Sendable {
        struct Light: Codable, Sendable {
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

    /// `foreground` places a layer in front of the actors. It is allowed for
    /// at most two pieces that keep to one side or sit low along the bottom.
    /// A model marks a layer that breaks the placement rule: on 2026-12-18 two
    /// scenes in a row ended at y = 898, two units above the line, and each
    /// cost the whole film. The layer itself is fine. It keeps its place among
    /// the depth layers and loses only the placement.
    /// Returns the one-based numbers of the pieces that lost it.
    func settlingForeground() -> (scene: DirectorScenery, demoted: [Int]) {
        var placed = 0, demoted: [Int] = []
        let settled = pieces.enumerated().map { index, piece -> Piece in
            var piece = piece
            guard piece.foreground == true else { return piece }
            let bounds = DirectorPart(piece.name, 0, 0, piece.paths.joined(separator: "\n")).art.bounds
            let allowed = placed < 2 && (bounds.maxX <= 400 || bounds.minX >= 1520 || bounds.minY >= 900)
            if allowed { placed += 1 } else { piece.foreground = nil; demoted.append(index + 1) }
            return piece
        }
        return (DirectorScenery(background: background, pieces: settled), demoted)
    }

    func layers() throws -> [Layer] {
        // The same text is the model's correction hint. It names the rule and
        // the layer by number, never the provider's own words.
        func invalid(_ reason: String) -> DirectionFailure {
            DirectionFailure("AI 原创场景未通过图层、路径或画幅检查（\(reason)）；未使用内置场景替代。")
        }
        guard background.range(of:#"^[A-Fa-f0-9]{6}$"#,options:.regularExpression) != nil else {
            throw invalid("background 须是 6 位十六进制颜色，不带 #")
        }
        guard (3...12).contains(pieces.count) else { throw invalid("pieces 需要 3–12 层，当前 \(pieces.count) 层") }
        guard Set(pieces.map(\.name)).count == pieces.count else { throw invalid("各层的 name 不能重复") }
        guard pieces.filter({ $0.foreground == true }).count <= 2 else { throw invalid("标 foreground 的图层最多 2 层") }
        let total = pieces.reduce(0) { $0+$1.paths.count }
        guard (12...100).contains(total) else { throw invalid("轮廓总数需为 12–100，当前 \(total)") }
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
            guard (2...20).contains(piece.paths.count) else {
                throw invalid("\(which)需要 2–20 条轮廓，当前 \(piece.paths.count) 条")
            }
            if let contour = piece.paths.firstIndex(where: { !Self.validContour($0) }) {
                throw invalid("\(which)第 \(contour + 1) 条轮廓不合规：6 位十六进制颜色、空格、M x y，接 L、Q 或 C 的整数坐标，以 Z 结尾；x 在 -300…2220，y 在 -300…1380")
            }
            let art = DirectorPart(piece.name,0,0,piece.paths.joined(separator:"\n")).art
            guard art.shapes.count == piece.paths.count, !art.bounds.isEmpty else { throw invalid("\(which)的轮廓无法解析") }
            var shapes = art.shapes
            let lights = piece.lights ?? []
            guard lights.count <= 8, Set(lights.map(\.path)).count == lights.count else {
                throw invalid("\(which)的 lights 最多 8 条，path 不能重复")
            }
            for light in lights {
                guard shapes.indices.contains(light.path), (0...360).contains(light.angle),
                      light.to.range(of:#"^[A-Fa-f0-9]{6}$"#,options:.regularExpression) != nil else {
                    throw invalid("\(which)的 lights 需要 0 起算的有效 path、0–360 的 angle 和 6 位十六进制颜色的 to")
                }
                shapes[light.path].gradient = Gradient(fromHex:shapes[light.path].fillHex,toHex:"#"+light.to,angleDeg:Double(light.angle))
            }
            let foreground = piece.foreground == true
            if foreground {
                let bounds = art.bounds
                guard (bounds.maxX <= 400 || bounds.minX >= 1520 || bounds.minY >= 900) else {
                    throw invalid("\(which)标了 foreground，但前景只能窄贴画面一侧，或压在 y 不小于 900 的底部")
                }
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
struct DirectorPropDrawing: Codable, Sendable {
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

/// Same-actor guard for a visual repair pass: trusted part names, rounded numbers and verified colours only.
struct DirectorIdentityAnchor {
    private static let joints = ["远腿","远臂","尾","躯干","头","近腿","近臂","衣带","饰物"]
    private static let slack = 0.25
    private struct Seal { let width:Double, height:Double, centre:Vec2, main:[String], present:[String] } // colours by filled area: >= 12 % plus the largest; >= 4 %
    private struct Reading { let parts:[String:Seal]; let head:Seal; let torso:Seal; let total:Rect }
    private let reading:Reading
    let prompt:String
    init(parts:[DirectorPart]) throws {
        let r = try Self.checked(parts); reading = r
        let kept = Self.joints.compactMap { name -> (String,Seal)? in r.parts[name].map { (name,$0) } }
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
        let paths = Set(newHead.art.shapes.map(\.commands))
        let minimum = max(3,paths.count/4)
        guard paths.subtracting(oldHead.art.shapes.map(\.commands)).count >= minimum,
              paths.subtracting(oldHead.lookingLeft().art.shapes.map(\.commands)).count >= minimum else {
            throw DirectionFailure("另一角度需要重新绘制头部轮廓，不能照搬或镜像侧面原画。")
        }
    }

    /// The rules that admit model art, read from the art itself.
    private static func checked(_ parts:[DirectorPart]) throws -> Reading {
        let bad = DirectionFailure("原画未通过模型图层校验，无法建立或比对同一演员锚点。")
        let labels = parts.map(\.joint)
        guard (4...9).contains(parts.count), (14...48).contains(parts.reduce(0) { $0+$1.art.shapes.count }), Set(labels).count == labels.count,
              labels.allSatisfy({ joints.contains($0) }), labels.contains("头"), labels.contains("躯干") else { throw bad }
        var seals:[String:Seal] = [:], boxes:[Rect] = []
        for part in parts {
            let b = part.art.bounds
            // Art bounds already carry half the widest stroke plus one unit. The
            // drawing validator admits contours in x -240...240 and y -520...0,
            // and feet stand on y = 0, so the same art is admitted here.
            let pad = (part.art.shapes.map { $0.strokeWidth.isFinite ? $0.strokeWidth/2 : 0 }.max() ?? 0) + 1
            guard !part.art.shapes.isEmpty, !b.isEmpty, [b.minX,b.minY,b.maxX,b.maxY,part.pivot.x,part.pivot.y].allSatisfy(\.isFinite),
                  pad.isFinite, b.minX >= -241-pad, b.maxX <= 241+pad, b.minY >= -521-pad, b.maxY <= 1+pad, b.contains(part.pivot) else { throw bad }
            var areas:[String:Double] = [:], sum = 0.0
            for shape in part.art.shapes {
                guard let ink = hex(shape.fillHex) else { throw bad }
                let a = area(shape)*min(1,max(0,shape.opacity)); guard a.isFinite else { throw bad }
                areas[ink, default:0] += a; sum += a
            }
            // A part drawn only with flat contours has no colour to compare.
            // It still anchors; nothing about it is refused for its colour.
            let top = sum > 0 ? areas.max(by:{ $0.value < $1.value })?.key : nil
            var main = sum > 0 ? areas.filter { $0.value >= sum*0.12 }.map { $0.key }.sorted() : []
            if let top, !main.contains(top) { main.append(top) }
            seals[part.joint] = Seal(width:b.width,height:b.height,centre:b.center,main:main,
                present:sum > 0 ? areas.filter { $0.value >= sum*0.04 }.map { $0.key }.sorted() : [])
            boxes.append(b)
        }
        let all = boxes.dropFirst().reduce(boxes[0]) { $0.union($1) }
        guard all.height >= 250, all.width >= 80, all.maxY >= -36, let head = seals["头"], let torso = seals["躯干"] else { throw bad }
        return Reading(parts:seals,head:head,torso:torso,total:all)
    }
    /// Trusted part names, in an order no paint-order shuffle can change.
    private static func listed(_ parts:[String:Seal]) -> String { joints.filter { parts[$0] != nil }.joined(separator:" ") }
    private static func sameColours(_ a:Seal,_ b:Seal) -> Bool {
        func rgb(_ h:String) -> [Double] { (0..<3).map { Double(Int(h.dropFirst($0*2).prefix(2),radix:16) ?? 0) } }
        // A channel distance <= 36 keeps lighting noise, not a new palette.
        func near(_ x:String,_ y:String) -> Bool { zip(rgb(x),rgb(y)).allSatisfy { abs($0.0-$0.1) <= 36 } }
        return a.main.allSatisfy { m in b.present.contains { near(m,$0) } } && b.main.allSatisfy { m in a.present.contains { near(m,$0) } }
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
    private static func area(_ s:VectorShape) -> Double {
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
