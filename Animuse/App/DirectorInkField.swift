import Foundation

// A drawing field is a coordinate system placed by the artist on this
// particular sheet. Everything sent to the renderer is still an explicit
// stroke. The identity of a field has no effect on its contents.
extension DirectorPencil {
    struct Field:Decodable,Equatable,Sendable {
        let name:String
        let frame:[Int]

        static let contract="""
        LOCAL DRAWING FIELDS. You can design your own tilted drawing areas. Optional "fields" is an array of up to 24 objects {"name":short label,"frame":[x0,y0,x1,y1,x2,y2]}. Use global paper coordinates, integers. Place the origin, end of the horizontal axis, end of the vertical axis. Those three corners represent local (0,0), (100,0), (0,100). A simple upright rectangle can be [left,top,right,bottom]. A field creates no visible marks. Give each an identifying label of 1–24 letters or digits. Place related fields so the forms meet and overlap on the same paper.
        Prefix each local line with "@n " before the colour, n is the zero-based field index. Use the full 0…100 range INSIDE that field for every point and control. Work with K or T and W, or the paired edges X, Y or BAND where available. Station distances are local. Ink widths after W or V remain in GLOBAL paper units. Untagged lines are on the global paper. Do not draw the frame, its label or any guides. Give enough room around each form for the tips and controls. Only the marks must lie on the paper. You design the framing, proportion, silhouette and every internal line.
        """

        static let bad=DirectionFailure("fields 是 1…24 个局部框。name 用 1…24 个字母、汉字或数字，frame 用四个整数表示左上、右下，或六个整数表示原点、横轴端、纵轴端。框的宽和高至少各 3，两个方向不能近乎重合。")
        static let badInk=DirectionFailure("局部画纸先写 @编号 再写颜色与 K、T、X、Y 或 BAND。所有点和控制柄在本格 0…100，W 后笔宽用整稿单位。若想用原稿坐标，直接去掉 @编号。")

        struct Basis {
            let corner,x,y:Vec2

            init(_ field:Field) throws {
                let v=field.frame
                guard !field.name.isEmpty,field.name.count<=24,field.name.utf8.count<=96,
                      field.name.allSatisfy({ $0.isLetter || $0.isNumber || $0=="_" || $0=="-" }),
                      [4,6].contains(v.count),v.allSatisfy({ (-4096...4096).contains($0) }) else { throw Field.bad }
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
                let p=corner+x*(u/100)+y*(v/100)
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
        return """
        To draw more inside any surviving field use "RRGGBB AT fieldID M ... Z" with explicit absolute M then L, Q or C, or "RRGGBB AT fieldID K ... W ..." or T with W. Use the fresh field IDs supplied below. Local 0…100. Frame corners are (0,0), (100,0), (0,100) or, for a rectangle, (0,0) and (100,100). Keep widths in paper units. PEN, LOOP and CELL always refer to their own IDs, never use AT with those commands.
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
