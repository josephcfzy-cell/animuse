import Foundation

/// A correction drawn across the *existing* vector layers of one joint.
/// The artist specifies both displacements on each section. Nothing is
/// inferred from a subject name, a style or a target width.
struct DirectorSectionEdit {
    typealias Canvas = DirectorFinish.Canvas
    typealias Sample = DirectorFinish.Form.Sample

    /// One eligible contour selects a frame of reference. The correction
    /// follows the binding, including its paint layers behind/in front of
    /// the parent. Never move just the unlocked subset of a binding.
    struct Guide {
        let owner:Int
        let layers:[Int]
        let vertical:Bool
        let low,high,first,last:Int
        let hinge:Vec2

        init?(_ sample:Sample,on canvas:Canvas) {
            guard canvas.ink == .character,sample.bounds.count==4,
                  canvas.layers.indices.contains(sample.layer) else { return nil }
            let name=DirectorPartLayout.owners[sample.on] ?? sample.on
            guard let parent=canvas.layers.firstIndex(where:{ $0.name==name }),
                  let anchors=canvas.layers[parent].anchors,anchors.count==2,
                  anchors[0].count==2,[4,6].contains(anchors[1].count) else { return nil }
            let members=canvas.layers.indices.filter {
                let layer=canvas.layers[$0].name
                return layer==name || DirectorPartLayout.owners[layer]==name
            }
            for i in members {
                let plate=canvas.layers[i]
                guard plate.hand==nil,plate.movement==nil,plate.protectBinding != true,
                      plate.limit>plate.paths.count,plate.before==plate.paths.count else { return nil }
            }
            let down=sample.axis=="y",u=down ? 0 : 1,v=1-u
            let pivot=anchors[0][v],points=anchors[1]
            let tip=points[2+v],end=points.count==6 ? points[4+v] : tip
            let a=pivot<tip ? pivot : max(tip,end)
            let b=pivot<tip ? min(tip,end) : pivot
            guard b-a>=12,points[v]>a,points[v]<b,
                  sample.bounds[u+2]-sample.bounds[u]>=4,members.contains(sample.layer) else { return nil }
            vertical=down
            low=sample.bounds[u]
            high=sample.bounds[u+2]
            first=a
            last=b
            owner=parent
            layers=members
            hinge=Vec2(Double(points[0]),Double(points[1]))
        }

        func description(_ id:Int,on canvas:Canvas) -> String {
            let selected=layers.map { canvas.layers[$0].name }.joined(separator:",")
            let joint=vertical ? hinge.y : hinge.x
            return "ID \(id), group [\(selected)], \(vertical ? "y" : "x") between \(first) and \(last), hinge at \(Int(joint)), reference sides \(low) and \(high)."
        }
    }

    static let instructions="""
    LINKED CONTOURS. For a group listed below, prefer a single redraw {"id":integer,"shifts":[[at,firstDelta,lastDelta],...]} when changing the gesture or volume of a whole limb. The shift affects EVERY line, paint and clothing layer in that binding. The elbow or knee moves with the drawing. Both ends stay put. On a y group use y for at, then signed x offsets of the two reference sides, positive to the right. On x use x then signed y offsets, positive down. Offsets are displacements, not final positions. Equal offsets bend the centre. Different offsets also change thickness. Supply 1–6 rows of integers in increasing order strictly between the stated endpoints. Leave at least 3 units between rows and to each endpoint. Zero offsets at both endpoints are implicit. Each offset is at most 48 units in magnitude. Keep the separation between the two shifted reference sides between 40% and 300% of the original. Use your own placement, direction and weight. For a linked change put just one ID of that group in redraw. Include its other selected IDs in keep to carry those strokes with it. Never combine a path and shifts in one group. If only one edge needs repair, use an individual path instead.
    """

    let guide:Guide
    private let knots:[Double]
    private let centre,stretch:Track
    private let reference:Double
    private let spacing:Double

    /// Interpolate translation and scale rather than the two boundaries.
    /// The latter can cross between adjacent narrow sections. A monotone
    /// cubic positive scale gives an invertible field at every height.
    private struct Track {
        let values:[Double]
        let slopes:[Double]
        init(_ values:[Double],at t:[Double]) {
            self.values=values
            var slopes=[Double](repeating:0,count:t.count)
            for i in 1..<(t.count-1) {
                let a=t[i]-t[i-1],b=t[i+1]-t[i]
                let left=(values[i]-values[i-1])/a,right=(values[i+1]-values[i])/b
                if left*right>0 {
                    slopes[i]=3*(a+b)/((2*b+a)/left+(b+2*a)/right)
                }
            }
            self.slopes=slopes
        }

        /// Value and derivative by the coordinate along the binding.
        func at(_ i:Int,_ h:Double,_ t:Double) -> (Double,Double) {
            let a=values[i],b=values[i+1]
            let v=(b-a)/h,p=slopes[i],q=slopes[i+1]
            let x=3*v-2*p-q,y=p+q-2*v
            return (a+h*t*(p+t*(x+t*y)),p+t*(2*x+3*t*y))
        }
    }

    init(_ guide:Guide,shifts:[[Int]]) throws {
        self.guide=guide
        let error=DirectionFailure("shifts 给 1…6 组 [截面位置,第一侧偏移,第二侧偏移] 整数。位置严格在 \(guide.first) 和 \(guide.last) 之间，彼此和两端至少隔 3。偏移绝对值至多 48，调整后两侧距离在原宽的 40%…300%。")
        guard (1...6).contains(shifts.count) else { throw error }
        var t=[Double(guide.first)],c=[0.0],s=[1.0]
        let width=Double(guide.high-guide.low)
        for row in shifts {
            // Check the individual integers before arithmetic, including
            // subtractions. They come directly from the provider.
            guard row.count==3,row[0]>guide.first,row[0]<guide.last,
                  (-48...48).contains(row[1]),(-48...48).contains(row[2]) else { throw error }
            let size=(width+Double(row[2]-row[1]))/width
            guard (0.4...3.0).contains(size) else { throw error }
            t.append(Double(row[0]))
            c.append(Double(row[1]+row[2])/2)
            s.append(size)
        }
        t.append(Double(guide.last))
        c.append(0)
        s.append(1)
        guard let gap=zip(t.dropFirst(),t).map({ $0.0-$0.1 }).min(),gap>=3,
              c.contains(where:{ $0 != 0 }) || s.contains(where:{ $0 != 1 }) else { throw error }
        knots=t
        spacing=gap
        reference=Double(guide.low+guide.high)/2
        centre=Track(c,at:t)
        stretch=Track(s,at:t)
    }

    private func axis(_ p:Vec2) -> Double { guide.vertical ? p.y : p.x }
    private func across(_ p:Vec2) -> Double { guide.vertical ? p.x : p.y }
    private func vector(_ u:Double,_ v:Double) -> Vec2 { guide.vertical ? Vec2(u,v) : Vec2(v,u) }

    /// Map a point and its tangent by the same Jacobian. In particular,
    /// at each fixed end this is the identity for both quantities.
    func map(_ p:Vec2,tangent d:Vec2 = .zero) -> (point:Vec2,tangent:Vec2) {
        let v=axis(p)
        guard v>knots[0],v<knots[knots.count-1] else { return (p,d) }
        var i=0
        while v>knots[i+1] { i+=1 }
        let h=knots[i+1]-knots[i],t=(v-knots[i])/h
        let (c,dc)=centre.at(i,h,t),(s,ds)=stretch.at(i,h,t)
        if c==0,s==1,dc==0,ds==0 { return (p,d) }
        let u=across(p)-reference
        return (vector(reference+c+s*u,v),vector(s*across(d)+(dc+ds*u)*axis(d),axis(d)))
    }

    var newHinge:[Int] {
        let p=map(guide.hinge).point
        return [Int(p.x.rounded()),Int(p.y.rounded())]
    }
}

extension DirectorSectionEdit {
    /// A cubic drawn through a non-affine field is no longer cubic.
    /// Match endpoint positions and derivatives and shorten the span
    /// until the resulting curve follows the transformed original. This
    /// applies to the implicit closing line as well as explicit edges.
    private struct Cubic {
        let p,a,b,q:Vec2
        func point(_ t:Double) -> Vec2 {
            let v=1-t
            return (p*(v*v*v)+a*(3*v*v*t))+(b*(3*v*t*t)+q*(t*t*t))
        }
    }

    private func fitted(_ src:Cubic,depth:Int,into pieces:inout [Cubic]) throws {
        guard pieces.count<30,depth<=12 else { throw Self.overflow }
        let start=map(src.p,tangent:src.a-src.p)
        let end=map(src.q,tangent:src.b-src.q)
        let curve=Cubic(p:start.point,a:start.point+start.tangent,b:end.point+end.tangent,q:end.point)
        // Bound advancement along the frame by the largest derivative
        // of the original Bézier. A short bend between two distant
        // endpoints must not be invisible to the sampling grid.
        let speed=max(abs(axis(src.a-src.p)),abs(axis(src.b-src.a)),abs(axis(src.q-src.b)))*3
        let steps=max(12,Int(ceil(8*speed/spacing)))
        for i in 1..<steps {
            let t=Double(i)/Double(steps)
            if map(src.point(t)).point.distance(to:curve.point(t))>0.055 {
                let (l,r)=PointEditing.splitCubic(src.p,src.a,src.b,src.q,0.5)
                try fitted(Cubic(p:src.p,a:l.0,b:l.1,q:l.2),depth:depth+1,into:&pieces)
                try fitted(Cubic(p:l.2,a:r.0,b:r.1,q:r.2),depth:depth+1,into:&pieces)
                return
            }
        }
        pieces.append(curve)
    }

    private static var overflow:DirectionFailure {
        DirectionFailure("shifts 需要太多曲线或会把笔画移出登记区域。请减少或拉开截面、减小偏移，或改用单笔 path。")
    }

    func path(_ source:String) throws -> String {
        let ink=DirectorInk.character
        guard ink.coordinates(source,withinCanvas:false) != nil,
              let shape=DirectorPart("",0,0,source).art.shapes.first,
              case .move(let first)?=shape.commands.first,case .close?=shape.commands.last else {
            throw DirectorInk.required
        }
        func pair(_ p:Vec2) -> String {
            " "+DirectorInk.coordinate(p.x)+" "+DirectorInk.coordinate(p.y)
        }
        var result=String(source.prefix(6))+" M"+pair(map(first).point)
        var from=first,changed=false
        for op in shape.commands.dropFirst() {
            let q:Vec2,a:Vec2,b:Vec2
            let original:String
            switch op {
            case .move: throw DirectorInk.required
            case .close,.line:
                if case .line(let to)=op { q=to;original=" L"+pair(to) }
                else { q=first;original="" }
                a=from.lerp(q,1.0/3)
                b=from.lerp(q,2.0/3)
            case .quad(let c,let to):
                q=to
                a=from.lerp(c,2.0/3)
                b=q.lerp(c,2.0/3)
                original=" Q"+pair(c)+pair(q)
            case .cubic(let c,let d,let to):
                a=c
                b=d
                q=to
                original=" C"+pair(c)+pair(d)+pair(q)
            }
            defer { from=q }
            let points=[from,a,b,q]
            if points.allSatisfy({ axis($0)<=Double(guide.first) }) ||
                points.allSatisfy({ axis($0)>=Double(guide.last) }) {
                result+=original
                continue
            }
            var pieces=[Cubic]()
            try fitted(Cubic(p:from,a:a,b:b,q:q),depth:0,into:&pieces)
            if pieces.count==1,let v=pieces.first,v.p==from,v.a==a,v.b==b,v.q==q {
                result+=original
                continue
            }
            changed=true
            for curve in pieces {
                // A straight segment under a constant lateral transform
                // stays a line. Omit a last L if Z already expresses it.
                let linear=curve.a.distance(to:curve.p.lerp(curve.q,1.0/3))<0.0001 &&
                    curve.b.distance(to:curve.p.lerp(curve.q,2.0/3))<0.0001
                if linear {
                    if !original.isEmpty || pieces.count>1 { result+=" L"+pair(curve.q) }
                } else { result+=" C"+pair(curve.a)+pair(curve.b)+pair(curve.q) }
            }
        }
        guard changed else { return source }
        result+=" Z"
        guard result.utf8.count<=1200,ink.coordinates(result) != nil else { throw Self.overflow }
        return result
    }

    func apply(to canvas:inout Canvas) throws {
        let parent=guide.owner
        let error=DirectionFailure("shifts 改后的关节必须在原层内，保留腕踝、指趾、着地高度和原有绑定。请调整位移或改用 path。")
        guard var anchors=canvas.layers[parent].anchors else { throw error }
        var changed=false
        for i in guide.layers {
            try Task.checkCancellation()
            let old=canvas.layers[i].paths
            let rows=try old.map(path)
            changed = changed || rows != old
            canvas.layers[i].paths=rows
        }
        guard changed else { throw DirectionFailure("shifts 没有改变任何路径。请改用 keep 或重交偏移。") }
        anchors[1].replaceSubrange(0...1,with:newHinge)
        let p=anchors[0]+anchors[1]
        func joint(_ i:Int) -> Vec2 { Vec2(Double(p[i]),Double(p[i+1])) }
        let limb=DirectorPart.Limb(hinge:joint(2),tip:joint(4),end:p.count==8 ? joint(6) : nil)
        let rows=canvas.layers[parent].paths
        let art=DirectorPart("",0,0,rows.joined(separator:"\n")).art
        guard rows.count==art.shapes.count,limb.valid(from:joint(0),in:art.bounds) else { throw error }
        canvas.layers[parent].anchors=anchors
    }
}
