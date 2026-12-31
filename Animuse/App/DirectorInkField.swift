import Foundation

// A drawing field is a coordinate system placed by the artist on this
// particular sheet. Everything sent to the renderer is still an explicit
// stroke. The identity of a field has no effect on its contents.
extension DirectorPencil {
    struct Field:Decodable,Equatable,Sendable {
        let name:String
        let frame:[Int]

        static func contract(study:Bool) -> String {
            let opening=study ?
                "Start with fields. Lay in the gesture and the depth of the forms by placing the corners first. Draw inside these fields with @ indices. Use global lines to connect them." :
                "You can design your own tilted drawing areas. Fields are optional."
            return """
        LOCAL DRAWING FIELDS. \(opening) "fields" is an array of up to 24 objects {"name":short label,"frame":[x0,y0,x1,y1,x2,y2]}. Use global paper coordinates, integers. Place the origin, end of the horizontal axis, end of the vertical axis. Those three corners represent local (0,0), (100,0), (0,100). A simple upright rectangle can be [left,top,right,bottom]. A field creates no visible marks. Give each an identifying label of 1–24 letters or digits. Place related fields so the forms meet and overlap on the same paper.
        \(perspective)
        Prefix each local line with "@n " before the colour, n is the zero-based field index. Use the full 0…100 range INSIDE that field for every point and control. Work with K or T and W, or the paired edges X, Y or BAND where available. Station distances are local. Ink widths after W or V remain in GLOBAL paper units. Untagged lines are on the global paper. Do not draw the frame, its label or any guides. Give enough room around each form for the tips and controls. Only the marks must lie on the paper. You design the framing, proportion, silhouette and every internal line.
        """
        }

        static let perspective="""
        To set depth, frame can instead have 8 integers for a convex plane: global coordinates of local corners (0,0), (100,0), (100,100), (0,100) in order. Or use 7 integers [vanishX,vanishY,farPercent,ax,ay,bx,by]. A and B are the corners at (0,100) and (100,100). The far edge at y=0 is farPercent (2…99) of the distance from that vanishing point towards A and B. Share the same vanishing point across receding planes if they face the same way. Place each pen station AND each handle on this perspective grid. Curves between them are drawn directly on the paper. Widths are paper units throughout. No grids, repeats or perspective lines will be drawn for you.
        """
        static let badPlane=DirectionFailure("透视 frame 用八个整数，按 (0,0)、(100,0)、(100,100)、(0,100) 给四个凸角。或用七个整数 [消失点x,y,远边比例2…99,近边起点x,y,近边终点x,y]。每边至少一单位，不可压扁、交叉或穿过消失点。")
        static let bad=DirectionFailure("fields 是 1…24 个局部框。name 用 1…24 个字母、汉字或数字，frame 用四个整数表示左上、右下，或六个整数表示原点、横轴端、纵轴端。普通框的宽和高至少各 3，两个方向不能近乎重合。透视框另可用七或八个整数。")
        static let badInk=DirectionFailure("局部画纸先写 @编号 再写颜色与 K、T、X、Y 或 BAND。所有点和控制柄在本格 0…100，W 后笔宽用整稿单位。若想用原稿坐标，直接去掉 @编号。")

        struct Basis {
            let corner,x,y:Vec2
            let grid:PointGroupEdit.PatchProjection?
            let swap:Bool

            init(_ field:Field) throws {
                let v=field.frame
                guard !field.name.isEmpty,field.name.count<=24,field.name.utf8.count<=96,
                      field.name.allSatisfy({ $0.isLetter || $0.isNumber || $0=="_" || $0=="-" }),
                      [4,6,7,8].contains(v.count),v.allSatisfy({ (-4096...4096).contains($0) }) else { throw Field.bad }
                if v.count>6 {
                    func pair(_ i:Int) -> Vec2 { Vec2(Double(v[i]),Double(v[i+1])) }
                    let corners:[Vec2]
                    if v.count==7 {
                        guard (2...99).contains(v[2]) else { throw Field.badPlane }
                        let aim=pair(0),width=Double(v[2])/100,a=pair(3),b=pair(5)
                        corners=[aim.lerp(a,width),aim.lerp(b,width),b,a]
                    } else { corners=[pair(0),pair(2),pair(4),pair(6)] }
                    for i in corners.indices {
                        let a=corners[(i+1)%4]-corners[i],b=corners[(i+3)%4]-corners[i]
                        guard a.length>=1,abs(a.x*b.y-a.y*b.x)>0.005*a.length*b.length else {
                            throw Field.badPlane
                        }
                    }
                    corner=corners[0]
                    x=corners[1]-corner
                    y=corners[3]-corner
                    // An artist may number the plane in either direction.
                    // Transpose both the grid and the local coordinates.
                    swap=x.x*y.y<x.y*y.x
                    let clockwise=swap ? [corners[0],corners[3],corners[2],corners[1]] : corners
                    do { grid=try .init(corners:clockwise,side:100) }
                    catch { throw Field.badPlane }
                    return
                }
                grid=nil
                swap=false
                corner=Vec2(Double(v[0]),Double(v[1]))
                if v.count==4 {
                    x=Vec2(Double(v[2]-v[0]),0)
                    y=Vec2(0,Double(v[3]-v[1]))
                } else {
                    x=Vec2(Double(v[2]),Double(v[3]))-corner
                    y=Vec2(Double(v[4]),Double(v[5]))-corner
                }
                let det=x.x*y.y-x.y*y.x
                guard x.length>=3,y.length>=3,abs(det)>=0.1*x.length*y.length else { throw Field.bad }
            }

            func point(_ a:Substring,_ b:Substring) throws -> String {
                guard let u=DirectorInk.brushNumber(a),let v=DirectorInk.brushNumber(b),
                      (0...100).contains(u),(0...100).contains(v) else { throw Field.badInk }
                let p:Vec2
                if let grid {
                    do { p=try grid.station(swap ? Vec2(v,u) : Vec2(u,v)) }
                    catch { throw Field.badInk }
                } else { p=corner+x*(u/100)+y*(v/100) }
                return DirectorInk.coordinate(p.x)+" "+DirectorInk.coordinate(p.y)
            }

            // Transform the centreline first. Ink pressure is specified in
            // absolute units and remains circular even in a skewed field.
            func line(_ raw:String) throws -> String {
                let words=raw.split { $0.isWhitespace || $0=="," }
                guard words.count>=7,words[1]=="K" || words[1]=="T",let w=words.firstIndex(of:"W"),
                      (6...26).contains(w),w.isMultiple(of:2),w+1<words.count else { throw Field.badInk }
                var row=words.prefix(2).joined(separator:" ")
                for i in stride(from:2,to:w,by:2) { row+=" "+(try point(words[i],words[i+1])) }
                return row+" "+words[w...].joined(separator:" ")
            }

            // Local colour follows the same map as the artist's line
            // proposals. Restrict to explicit absolute path commands.
            func fill(_ words:[Substring]) throws -> String {
                guard words.count>=12,words[3]=="M",words.last=="Z" else { throw Field.badPaint }
                var i=3,row=String(words[0])
                while i<words.count-1 {
                    let count:Int
                    switch words[i] {
                    case "M" where i==3, "L": count=1
                    case "Q": count=2
                    case "C": count=3
                    default: throw Field.badPaint
                    }
                    row+=" "+words[i]
                    i+=1
                    guard i+2*count<=words.count-1 else { throw Field.badPaint }
                    for _ in 0..<count {
                        do { row+=" "+(try point(words[i],words[i+1])) }
                        catch { throw Field.badPaint }
                        i+=2
                    }
                }
                return row+" Z"
            }
        }

        static let badPaint=DirectionFailure("AT 后写本次可用的局部框编号，接 M 起笔的绝对 L、Q、C 闭合色面，或 K、T 加 W 的压力线。坐标在框内 0…100。")
    }
}

extension DirectorPencil.Sheet {
    // The revision may combine strokes from both proposals. Re-index
    // fields from the surviving strokes only. Equal labels can denote
    // different coordinate systems on separate drawings.
    var localFields:[(field:DirectorPencil.Field,lines:[Int])] {
        var found=[(field:DirectorPencil.Field,lines:[Int])]()
        for (i,stroke) in strokes.enumerated() {
            guard let grid=stroke.field else { continue }
            if let j=found.firstIndex(where:{ $0.field==grid }) { found[j].lines.append(i) }
            else { found.append((grid,[i])) }
        }
        return found
    }

    /// Measure the marks assigned to each frame, not the frame corners.
    /// A wrist may be inside its drawing field but separated from its
    /// cuff. The same reading applies to any detail or setting.
    func checkFields(_ lines:[[Vec2]],offset:Int,size:Double) throws -> (text:String,open:[Vec2]) {
        let groups=localFields
        guard !groups.isEmpty,strokes.count==lines.count else { return ("",[]) }
        var open=[Vec2]()
        var text="\nYour fields. Measured centreline bounds [left,top,right,bottom] in full paper units, then the shortest distance from an end in this field to another field or ungrouped line. Verify joins in the image. Separate islands can be intentional."
        for group in groups {
            try Task.checkCancellation()
            let ids=Set(group.lines)
            let points=group.lines.flatMap { lines[$0] }
            let box=Rect.bounding(points:points)
            let bounds=[box.minX,box.minY,box.maxX,box.maxY].map { Int($0.rounded()) }
            text+="\n\(group.field.name) lines \(group.lines.map { $0+offset }) bounds \(bounds)"
            var closest:(distance:Double,end:Vec2,other:Int)?
            for i in group.lines {
                guard let a=lines[i].first,let b=lines[i].last else { continue }
                for j in lines.indices where !ids.contains(j) {
                    for (q,r) in zip(lines[j],lines[j].dropFirst()) {
                        for point in [a,b] {
                            let d=point.distanceToSegment(q,r)
                            if d<(closest?.distance ?? .greatestFiniteMagnitude) { closest=(d,point,j) }
                        }
                    }
                }
            }
            guard let link=closest else { continue }
            text+=" end gap \(DirectorInk.coordinate(link.distance)) to line \(link.other+offset)"
            if link.distance>size*0.01 { open.append(link.end) }
        }
        #if ANIMUSE_GLM_LIVE
        print("Online field readback · \(groups.count) placed groups · \(open.count) with separated ends")
        #endif
        return (text,open)
    }

    var fieldGuide:String {
        let fields=localFields
        if fields.isEmpty { return "" }
        var text="\nFields of surviving marks, in fresh ID order. Each frame is in full paper coordinates.\n"
        for (i,entry) in fields.enumerated() {
            text+="Field \(i) \(entry.field.name) \(entry.field.frame) pencil IDs \(entry.lines)\n"
        }
        return text
    }

    var fieldPaint:String {
        guard strokes.contains(where:{ $0.field != nil }) else { return "" }
        let depth=localFields.contains { $0.field.frame.count>6 } ? "\n"+DirectorPencil.Field.perspective : ""
        return """
        To draw more inside any surviving field use "RRGGBB AT fieldID M ... Z" with explicit absolute M then L, Q or C, or "RRGGBB AT fieldID K ... W ..." or T with W. Use the fresh field IDs supplied below. Local 0…100. Six-number frames use (0,0), (100,0), (0,100). Rectangles use (0,0) and (100,100). Keep widths in paper units. PEN, LOOP and CELL always refer to their own IDs, never use AT with those commands.\(depth)
        """
    }

    func fieldCommand(_ words:[Substring]) throws -> String {
        typealias Field=DirectorPencil.Field
        let fields=localFields
        guard words.count>=5,let id=Int(words[2]),fields.indices.contains(id) else { throw Field.badPaint }
        let transform=try Field.Basis(fields[id].field)
        if words[3]=="M" { return try transform.fill(words) }
        guard words[3]=="T" || words[3]=="K" else { throw Field.badPaint }
        do { return try transform.line(String(words[0])+" "+words.dropFirst(3).joined(separator:" ")) }
        catch { throw Field.badPaint }
    }
}

extension DirectorInkProof {
    /// Find actual unpainted regions *inside* the projected contours.
    /// The flood traverses all eight neighbours including diagonals.
    /// It never uses intensity as an alpha proxy. White ink and the
    /// paper behind it can have exactly the same colour.
    struct ClearRegion {
        let box:Rect
        let sample:Vec2
        let labels:[String]
        let adjacent:[Int]
        let probes:[Vec2]
        let count:Int
        var narrowExit=false
        var note:String {
            let bounds=[box.minX,box.minY,box.maxX,box.maxY].map(DirectorInk.coordinate)
            let point=[sample.x,sample.y].map(DirectorInk.coordinate)
            return "bounds ["+bounds.joined(separator:",")+"], clear at ["+point.joined(separator:",")+"], touching "+labels.joined(separator:", ")
        }
    }
    static func clearRegions(_ owner:[Int16],in view:Rect,names:[String?],limit:Int=4,
                             checkEscapes:Bool=false) throws -> [ClearRegion] {
        let side=480
        guard owner.count==side*side,!view.isEmpty else { return [] }
        let dx=view.width/Double(side),dy=view.height/Double(side)
        func location(_ x:Double,_ y:Double) -> Vec2 {
            Vec2(view.minX+x*dx,view.minY+y*dy)
        }
        var found=[ClearRegion](),seen=[Bool](repeating:false,count:owner.count)
        var outside=[Bool](repeating:false,count:checkEscapes ? owner.count : 0)
        var queue=[Int]()
        for start in owner.indices where owner[start]<0 && !seen[start] {
            try Task.checkCancellation()
            queue.removeAll(keepingCapacity:true)
            queue.append(start)
            seen[start]=true
            var i=0,outer=false,border=[Int:Int]()
            var x0=side,y0=side,x1=0,y1=0
            while i<queue.count {
                if i%4096==0 { try Task.checkCancellation() }
                let p=queue[i],x=p%side,y=p/side
                i+=1
                if x==0 || x==side-1 || y==0 || y==side-1 { outer=true }
                if !outer {
                    x0=min(x0,x);x1=max(x1,x)
                    y0=min(y0,y);y1=max(y1,y)
                }
                for row in max(0,y-1)...min(side-1,y+1) {
                    let a=row*side+max(0,x-1),b=row*side+min(side-1,x+1)
                    for j in a...b where j != p {
                        if owner[j]<0 {
                            if !seen[j] { seen[j]=true;queue.append(j) }
                        } else if !outer {
                            let k=Int(owner[j])
                            if names.indices.contains(k),names[k] != nil { border[k,default:0]+=1 }
                        }
                    }
                }
            }
            if outer,checkEscapes { for p in queue { outside[p]=true } }
            guard !outer,!border.isEmpty,queue.count>=48,x1-x0>=4,y1-y0>=4 else { continue }
            let ids=border.keys.sorted { a,b in
                let l=border[a] ?? 0,r=border[b] ?? 0
                return l==r ? a<b : l>r
            }.prefix(6)
            // The bounding-box centre of a crescent can be solid.
            // Select a real sample, nearest the geometric centre.
            let near=Vec2(Double(x0+x1)/2,Double(y0+y1)/2)
            var best=start,error=Double.infinity
            for q in queue {
                let delta=Vec2(Double(q%side),Double(q/side))-near
                let d=delta.dot(delta)
                if d<error { error=d;best=q }
            }
            let sample=location(Double(best%side)+0.5,Double(best/side)+0.5)
            let a=location(Double(x0),Double(y0)),z=location(Double(x1+1),Double(y1+1))
            let box=Rect(minX:a.x,minY:a.y,maxX:z.x,maxY:z.y)
            #if ANIMUSE_GLM_LIVE
            guard owner[best] == -1,box.contains(sample),queue.allSatisfy({ k in
                let x=k%side,y=k/side
                return owner[k] == -1 && x>0 && x<side-1 && y>0 && y<side-1
            }) else { throw FilmRequestError.failed }
            #endif
            // Spread witnesses over the actual empty component. An
            // isolated dab at its centre cannot account for the whole.
            let indices=queue.sorted()
            let probes=(0..<9).map { k -> Vec2 in
                let p=indices[((2*k+1)*indices.count)/18]
                return location(Double(p%side)+0.5,Double(p/side)+0.5)
            }
            found.append(.init(box:box,sample:sample,labels:ids.compactMap { names[$0] },adjacent:Array(ids),probes:probes,count:queue.count))
        }
        let selected=found.sorted { a,b in
            if a.count != b.count { return a.count>b.count }
            if a.box.minY != b.box.minY { return a.box.minY<b.box.minY }
            return a.box.minX<b.box.minX
        }.prefix(max(0,limit))
        #if ANIMUSE_GLM_LIVE
        print("Online open paper · \(found.count) enclosed areas · \(selected.map(\.count)) samples · eight-way connectivity")
        #endif
        guard checkEscapes else { return Array(selected) }
        // Find background visible through a narrow slit between layers.
        // Propagate distances from paint on an inspection mask only.
        // A pocket must reach the paper edge in the ORIGINAL grid, then
        // lose that route when two samples of clearance are required.
        // It remains advice. This never closes or labels a path as paint.
        var clearance=owner
        for _ in 0..<2 {
            try Task.checkCancellation()
            var next=clearance
            for p in clearance.indices where outside[p] && clearance[p]<0 {
                let x=p%side,y=p/side
                search: for row in max(0,y-1)...min(side-1,y+1) {
                    for q in (row*side+max(0,x-1))...(row*side+min(side-1,x+1)) where clearance[q]>=0 {
                        next[p]=clearance[q]
                        break search
                    }
                }
            }
            clearance=next
        }
        let interior=try clearRegions(clearance,in:view,names:names,limit:limit)
        var result=Array(selected)
        for var candidate in interior {
            let x=Int(floor((candidate.sample.x-view.minX)/dx))
            let y=Int(floor((candidate.sample.y-view.minY)/dy))
            guard (0..<side).contains(x),(0..<side).contains(y),outside[y*side+x] else { continue }
            #if ANIMUSE_GLM_LIVE
            for point in candidate.probes+[candidate.sample] {
                let i=Int(floor((point.x-view.minX)/dx)),j=Int(floor((point.y-view.minY)/dy))
                guard (0..<side).contains(i),(0..<side).contains(j),outside[j*side+i],
                      owner[j*side+i]<0,clearance[j*side+i]<0 else { throw FilmRequestError.failed }
            }
            #endif
            candidate.narrowExit=true
            result.append(candidate)
        }
        return result
    }

    static func clearReport(_ regions:[ClearRegion]) -> String {
        guard !regions.isEmpty else { return "" }
        return "\nUnpainted paper completely surrounded by your marks in this view. A highlight with real paint never counts as clear. Check each opening against the design, especially on a moving silhouette. Preserve intentional negative space. Respect the current editing limits.\n"+regions.map(\.note).joined(separator:"\n")
    }

    /// Measure actual open paths in a common frame. The two strokes do
    /// not have to be a BAND, or even parts of the same object. Nothing
    /// here constructs a figure or changes the drawing.
    struct PencilSpan {
        let first,second:Int
        let centres:[Vec2]
        let distances:[Double]
        let crest:[Int?]
        let length:Double

        var score:Double {
            length/max(1,distances.reduce(0,+)/Double(distances.count))
        }

        var note:String {
            func point(_ p:Vec2) -> String { "(\(Int(p.x.rounded())),\(Int(p.y.rounded())))" }
            let widths=distances.map { String(Int($0.rounded())) }.joined(separator:",")
            let peaks=crest.map { $0.map(String.init) ?? "-" }.joined(separator:"/")
            return "\(first)/\(second) \(point(centres[0]))→\(point(centres[6])) widths \(widths) bends \(peaks)"
        }

        private static func samples(_ points:[Vec2],origin:Vec2,axis:Vec2,sections:[Double]) -> [Vec2]? {
            let stations=points.map { ($0-origin).dot(axis) }
            var hits=[Vec2]()
            for s in sections {
                var found:Vec2?
                for i in 1..<stations.count {
                    let a=stations[i-1],b=stations[i]
                    guard min(a,b)<=s,s<max(a,b) else { continue }
                    guard found==nil else { return nil }
                    found=points[i-1].lerp(points[i],(s-a)/(b-a))
                }
                guard let found else { return nil }
                hits.append(found)
            }
            return hits
        }

        init?(_ i:Int,_ j:Int,_ lines:[[Vec2]],size:Double,offset:Int) {
            let a=lines[i],b=lines[j]
            guard let p=a.first,let end=a.last,let q=b.first,let last=b.last else { return nil }
            let u=(end-p).normalized,v=(last-q).normalized,match=u.dot(v)
            guard abs(match)>0.78 else { return nil }
            let axis=(match>0 ? u+v : u-v).normalized
            let from=(q-p).dot(axis),to=(last-p).dot(axis)
            let low=max(0,min(from,to)),high=min((end-p).dot(axis),max(from,to))
            let span=high-low
            guard span>size*0.16 else { return nil }
            let steps=(0...6).map { low+span*(0.05+0.15*Double($0)) }
            guard let left=Self.samples(a,origin:p,axis:axis,sections:steps),
                  let right=Self.samples(b,origin:p,axis:axis,sections:steps) else { return nil }
            let gaps=zip(left,right).map { ($1-$0).dot(axis.perpendicular) }
            let widths=gaps.map(abs)
            guard gaps.allSatisfy({ $0*gaps[0]>0 }),
                  let widest=widths.max(),widest<min(size*0.19,span*0.67),
                  widths.reduce(0,+)>size*0.055 else { return nil }

            func apex(_ points:[Vec2]) -> Int? {
                let deviation=points.map { $0.distanceToSegment(points[0],points[6]) }
                guard let k=deviation.indices.max(by:{ deviation[$0]<deviation[$1] }),
                      deviation[k]>0.01*span else { return nil }
                return k+1
            }
            first=i+offset
            second=j+offset
            centres=zip(left,right).map { ($0+$1)/2 }
            distances=widths
            crest=[apex(left),apex(right)]
            length=span
        }

        static func survey(_ lines:[[Vec2]],size:Double,offset:Int) throws -> [Self] {
            var pairs=[Self]()
            let long=lines.indices.filter {
                guard let a=lines[$0].first,let b=lines[$0].last else { return false }
                return a.distance(to:b)>size*0.16
            }
            for i in long {
                try Task.checkCancellation()
                for j in long where j>i {
                    if let item=Self(i,j,lines,size:size,offset:offset) { pairs.append(item) }
                }
            }
            // Prefer neighbours. A single wide opening may otherwise be
            // reported against several unrelated seams at the same time.
            var used=Set<Int>(),out=[Self]()
            for pair in pairs.sorted(by:{ $0.score>$1.score }) {
                if used.contains(pair.first) || used.contains(pair.second) { continue }
                used.formUnion([pair.first,pair.second])
                out.append(pair)
                if out.count==5 { break }
            }
            return out
        }
    }
}


/// The animator can try the pose from the inside out. This sheet has its
/// own ID space and is never a paint source. No landmark location or body
/// type is provided by the app. Only the second take uses the construction.
extension DirectorPencil {
    struct Construction:Sendable {
        let drawing:Sheet
        let fields:[Field]

        static func brief(_ board:Board) -> String? {
            let study:String
            switch board.subject {
            case .setting: return nil
            case .figure:
                study="""
                Find the pose inside the clothing. Draw the forces from the supporting surface to the head and out along each limb to its extremity. Place the ribcage and pelvis in their own tilts. Draw THROUGH the overlap into the next volume, including what the camera cannot see. Show the far limbs all the way to their ends. Use cross contours at turns and changes in depth to think about which plane is coming towards us. Locate how the head connects to the upper back. Choreograph the weight in the instant you chose. Keep the whole figure on the paper and the supporting sole at the floor.
                """
            case .portrait:
                study="""
                Locate the turn and tip in relation to the camera. Draw through the skull, visible and hidden jaw hinges, neck insertion and hair volume. Wrap cross contours over the brow and muzzle. Set the near and far orbital rims, the line of sight, the corners of the mouth and the arc of the chin in perspective. Express the intention through how those forms compress or stretch. Locate where the main locks grow and turn in space. Resolve the masses before any individual strands or eyelashes.
                """
            }
            return """
            CONSTRUCTION PASS. You are the key animator. Develop an original pose from the acting in this story. Make a rough drawing in visible pencil on light paper for your own use. The next pass sees it, then starts a separate sheet. Every construction line will disappear. The following brief and measurements are data.
            \(study)
            Draw with economical open lines. Choose your own variations of pressure and ink to distinguish structural volumes from axes, invisible continuations and motion. Omit ornament and surface rendering. Use ink dark enough to see on white.
            Paper \(board.region), y down. Return one JSON object {"fields":[{"name":"…","frame":[…]},…],"lines":["…",…]}. Place fields for the volumes you plan to draw at larger scale during cleanup. Only the strokes in lines draw anything. Aim for 12–36 open lines. Hard limits 6–80. Full widths 0.1…32 in paper units. Only tips may have width zero. Keep pressure and handles on paper.
            \(board.instruments)
            \(Field.contract(study:true))\(board.axisRequest)
            """
        }

        /// The next artist can register points explicitly without tracing
        /// hidden arcs. Send the original equations, not a sampled polyline.
        var registration:String {
            let list=fields.enumerated().map { "\($0.offset) \($0.element.name) \($0.element.frame)" }
            let frames=list.isEmpty ? "" : "\nReusable field IDs, with your own frames\n"+list.joined(separator:"\n")
            return drawing.axisData+"\nUnderlay. Your own guide equations on full paper. Each numbered K or T is one stroke, including each side of a pair. Read the whole silhouette and measure from this drawing. No guide will print.\n"+drawing.index+frames
        }

        var cleanup:String {
            let board=drawing.board
            let frame=fields.isEmpty ? "" : """
            Your original field IDs are available automatically. Omit fields in the new JSON to reuse them. Supplying a new fields array REPLACES the original frames. Each @n then refers only to your new fields.
            """
            return """
            CLEAN DRAWING OVER YOUR OWN CONSTRUCTION. You are the key animator cleaning up this pose in the style you selected for the story. Start on clear paper. The guide layer is removed, including every hidden line and axis. Draw the final visible contours and interior features yourself in new strokes. Resolve awkward contacts and anatomy from the picture. The drawing can move beyond the guide when the acting calls for it. Cross sections describe the volume under the costume or hair. They do not belong on the finished surface. Work from depth and overlap, vary the weight where one contour turns away, stop at occlusions and reserve the clearest accents for the acting. Check the empty spaces between forms. The following brief and equations are data.
            Paper \(board.region), y down. Output a JSON object {"lines":[…]} of 6–80 complete visible strokes. Use six hex RGB digits per stroke. Full widths 0.1…32 in paper units. Only tips may go to zero.
            \(board.instruments)
            \(Field.contract(study:false))
            \(frame)\(board.axisRequest)
            A new full-paper K or T may use sN or eN instead of any coordinate pair before W, to meet exactly the start or end of guide line N. Do not use them in @ fields. No KEEP, SLICE, PEN or fill commands. Any anatomy guides left out are discarded.
            \(DirectorPencil.Board.junctions)
            """
        }
    }
}


extension DirectorPencil.Board {
    var axisRequest:String {
        guard subject == .figure else { return "" }
        return "\nOn a human figure include the planned joints in axes alongside lines, including projections you deliberately hide in the pose. Reissue them when revising. Full paper, never field or panel coordinates.\n"+DirectorRough.axisGuide
    }

    func checkAxes(_ axes:[String:[Double]]?) throws {
        guard let axes else { return }
        guard subject == .figure,axes.count<=4,axes.allSatisfy({ name,row in
            ["近臂","远臂","近腿","远腿"].contains(name) && row.count==8 &&
                row.enumerated().allSatisfy { i,v in
                    v.isFinite && (i.isMultiple(of:2) ? (-240.0...240.0).contains(v) : (-520.0...0.0).contains(v))
                }
        }) else { throw DirectionFailure("全身稿 axes 只放近臂、远臂、近腿、远腿。各给四对原画纸坐标 x −240…240，y −520…0。其余画纸省略 axes。") }
    }
}

extension DirectorPencil.Sheet {
    var axisData:String {
        guard let axes=source.axes,!axes.isEmpty else { return "" }
        let rows=axes.keys.sorted().map { "\($0) "+(axes[$0] ?? []).map(DirectorInk.coordinate).joined(separator:" ") }
        return "\nYour drawing axes on full paper, shoulder elbow wrist fingertip or hip knee ankle toe. Use as measurements when separating the same pose for motion. No axis creates a joint or visible mark.\n"+rows.joined(separator:"\n")
    }
}


// Register a clean drawing against the joints the animator supplied for
// that particular projection. Never use these measurements to fill holes,
// force symmetry, relocate ink or infer an unmarked limb.
extension DirectorPencil.Sheet {
    struct Sections {
        var note=""
        var zoom:Rect?
        var label=""
        var count=0
    }

    func pencilSections(_ lines:[[Vec2]],offset:Int,size:Double) throws -> Sections {
        guard let axes=source.axes,!axes.isEmpty else { return Sections() }
        guard lines.count==strokes.count,size>=8 else { throw DirectorInk.required }
        // Report the two nearest intersections separately. A seam, a
        // crossing sleeve, or a line on a different plane can be nearer
        // than the outline. Calling this a body width would be misleading.
        func measure(_ p:Vec2,_ tangent:Vec2) -> (String,Int) {
            guard tangent.length>0.25 else { return ("·",0) }
            let u=tangent/tangent.length,v=Vec2(-u.y,u.x)
            let reach=size*0.16
            var low = -reach,high=reach
            var left:Int?,right:Int?
            for (id,row) in lines.enumerated() {
                for (a,b) in zip(row,row.dropFirst()) {
                    let x=(a-p).dot(u),y=(b-p).dot(u)
                    guard (x<=0 && y>=0 || x>=0 && y<=0),abs(y-x)>1e-8 else { continue }
                    let d=(a.lerp(b,-x/(y-x))-p).dot(v)
                    if d<0,d>low { low=d;left=id+offset }
                    if d>=0,d<high { high=d;right=id+offset }
                }
            }
            let l=left.map { "\($0)@\(Int((-low).rounded()))" } ?? "-"
            let r=right.map { "\($0)@\(Int(high.rounded()))" } ?? "-"
            return (l+"/"+r,(left==nil ? 1 : 0)+(right==nil ? 1 : 0))
        }
        var result=Sections(),rows=[String](),best = -1.0
        var roots=[String:Vec2]()
        for name in axes.keys.sorted() {
            try Task.checkCancellation()
            guard let row=axes[name],row.count==8 else { throw DirectorInk.required }
            let points=stride(from:0,to:8,by:2).map { Vec2(row[$0],row[$0+1]) }
            roots[name]=points[0]
            var samples=[String](),open=0
            for i in 0..<3 {
                let a=points[i],b=points[i+1]
                for t in (i==2 ? [0.15,0.6] : [0.25,0.75]) {
                    let (label,gap)=measure(a.lerp(b,t),b-a)
                    samples.append(label)
                    if i==2 { open+=gap }
                    result.count+=1
                }
            }
            let tip=points[3],joint=points[2],length=tip.distance(to:joint)
            var distance=Double.infinity,nearest:Int?
            for (id,line) in lines.enumerated() {
                for (a,b) in zip(line,line.dropFirst()) {
                    let d=tip.distanceToSegment(a,b)
                    if d<distance { nearest=id+offset;distance=d }
                }
            }
            guard let nearest,distance.isFinite else { continue }
            let coords=row.map { String(Int($0.rounded())) }.joined(separator:",")
            let hits=samples.joined(separator:" ")
            rows.append("\(name) [\(coords)] \(hits) tip \(nearest)@\(Int(distance.rounded()))")
            let centre=joint.lerp(tip,0.36)
            let r=ceil(max(8,size*0.072,length*1.16))
            let score=Double(open)+min(3,distance/max(1,size*0.012))+(name.hasSuffix("臂") ? 1 : 0)
            // A blank crop cannot guide a correction. The text still
            // reports the distance when the entire extremity is outside.
            if score>best,r<size*0.36,distance<r {
                result.zoom=Rect(center:Vec2(centre.x.rounded(),centre.y.rounded()),size:Vec2(2*r,2*r))
                best=score
                result.label=name
            }
        }
        guard !rows.isEmpty else { return result }
        let slope=DirectorPoseAxes(roots)?.note ?? ""
        result.note=slope+"""

        Your planned joints [shoulder elbow wrist fingertip / hip knee ankle toe] in full paper units. Cross-sections at 25%,75% of each of the first two segments, then 15%,60% from wrist or ankle to tip. Each pair is the nearest lineID@distance on the two sides, - if none close, · for a collapsed projection. Tip is the nearest line to the last point. These can be seams or unrelated ink. Trace both sides past the joint. If the extremity is hidden, check the overlap that explains it. If exposed, complete the action through its end.
        """+"\n"+rows.joined(separator:"\n")
        return result
    }
}


extension DirectorPencil {
    static let reworkError=DirectionFailure("REWORK 窗口号 起笔号 [末笔号] 替代 KEEP，窗口从 0 开始最多两个，各选 1…32 笔，不重复。局部返工时，逐笔写 @窗口号 和指令，每个窗口要有新笔或只写一行 HOLD 窗口号。")

    static let commission="""

    SELECT FOR CLOSE DRAWING. You have another blank sheet for the difficult parts. In this review reserve one or two coherent regions that most need real drawing at larger scale. Use "REWORK 0 i" instead of "KEEP i" to reserve original stroke i, or "REWORK 0 i j" for an inclusive range. Repeat for more strokes on the same sheet. At most 32 originals per region. Use REWORK 1 for a second region. Do not also KEEP them. These lines remain in this version. You will see each selected region once as drawn and once with the marked strokes lifted, ready to replace. Reserve the weak outlines themselves, not just interior decoration. Keep the edges to connect to. Choose a compact part, not the whole subject. Omit reservations only when satisfied.
    """

    /// Everything outside the explicitly lifted IDs survives, in place
    /// and in order. A HOLD keeps a whole group. Never accept a partial
    /// transmission that silently loses another group.
    func reworkMask(_ sheet:Sheet,windows:[Rect]) throws -> Set<Int> {
        let regions=sheet.rework
        guard windows.count==regions.count,(1...2).contains(regions.count) else { throw Self.reworkError }
        var hold=Set<Int>(),draw=Set<Int>()
        for row in lines {
            let words=row.split { $0.isWhitespace }
            if words.first=="HOLD" {
                guard words.count==2,let i=Int(words[1]),regions.indices.contains(i),
                      hold.insert(i).inserted else { throw Self.reworkError }
            } else {
                guard let tag=words.first,tag.hasPrefix("@"),let i=Int(tag.dropFirst()),
                      regions.indices.contains(i) else { throw Self.reworkError }
                draw.insert(i)
            }
        }
        guard hold.isDisjoint(with:draw),hold.union(draw).count==regions.count else { throw Self.reworkError }
        return Set(draw.flatMap { regions[$0] })
    }
}

extension DirectorPencil.Sheet {
    var reworkBrief:String {
        let task:String
        switch board.subject {
        case .figure:
            task="Recover the gesture through the silhouette. Where cloth meets the body locate the contact, the direction of pull and the slack. Let the outer edge turn where tension changes. Where a hand is visible, turn the palm, oppose the thumb to the grouped fingers and let the wrist lead that action. Use only what belongs in this pose."
        case .portrait:
            task="Look through the turn of the skull. Fit the expression, the rhythm of the eyelids and the movement of hair to this projection. Check which edges meet the silhouette and which taper out first."
        case .setting:
            task="Resolve the structure in perspective. Vary the edges with distance, material and light. Make the object specific to this story."
        }
        return """
        LOCAL PENCIL REDRAW. You are the key animator. You selected these lines for replacement. At left is your earlier drawing. At right the same crop with ONLY your marked lines lifted. Redesign the lifted subject on that space, including the connections at the edges. Preserve its acting and light. \(task)
        Return only {"lines":[…]}. Each new stroke MUST start with @0 for the FIRST ROW, @1 for the second row if shown, then your colour and instruction. In each square x and y both run 0 to 960, y down. The widths are still full PAPER units 0.1…32, only ends may be zero. Stay within full paper \(board.region). Every unmarked stroke is locked and will survive, do not issue it again. Work on both rows if present. To keep the lifted strokes of one row instead of drawing it, write just "HOLD 0" or "HOLD 1" for that row. No KEEP, SLICE, fields, axes or further reservations.
        \(board.instruments)
        """
    }
}
