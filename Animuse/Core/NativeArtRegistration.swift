import Foundation

/// A contact in canvas pixels. "behind" must be painted first, with real
/// underpaint. "front" must be visible on the finished disk, not just present
/// elsewhere in its layer. Unregistered v1 masters retain their old behaviour.
struct NativeArtSeam: Codable, Hashable {
    let id:String, behind:String, front:String
    let x:Int, y:Int, radius:Int

    static func check(_ seams:[Self], width:Int=4096,height:Int=4096, order:[String]?=nil) throws {
        func key(_ s:String)->Bool {
            let b=s.utf8;guard let f=b.first,b.count<=32,(97...122).contains(f) else{return false}
            return b.allSatisfy{ (97...122).contains($0) || (48...57).contains($0) || $0==45 }
        }
        guard seams.count<=24,Set(seams.map(\.id)).count==seams.count else {throw ArtRegistrationError("计划最多24个接点，ID不得重复。")}
        for s in seams {
            guard key(s.id),key(s.behind),key(s.front),s.behind != s.front,(2...12).contains(s.radius),
                  (s.radius...width-s.radius).contains(s.x),(s.radius...height-s.radius).contains(s.y)
            else { throw ArtRegistrationError("接点需有安全的不同前后件 ID，半径2–12像素且整个圆在画布内。") }
            if let order {
                guard let b=order.firstIndex(of:s.behind),let f=order.firstIndex(of:s.front),b<f
                else {throw s.reject("指定前后件不在构图中，或绘制顺序反了。")}
            }
        }
    }
    func reject(_ reason:String)->ArtRegistrationError {
        .init("接点 "+id+" ["+behind+" → "+front+"] ("+String(x)+","+String(y)+"), r="+String(radius)+"px: "+reason)
    }
}

struct ArtRegistrationError: LocalizedError {
    let message:String
    init(_ s:String){message=s}
    var errorDescription:String? {message}
}

enum NativeArtRegistration {
    /// Conservative opacity bounds across a complete disk, not five independent
    /// point samples. A connected band is guaranteed by one fully covering shape
    /// (or multiple fully covering translucent shapes). Tiled partial shapes
    /// or a gradient whose minimum alpha is too small may be conservatively refused.
    struct Alpha {
        var low=0.0, high=0.0
        mutating func over(_ s:Alpha){low=s.low+(1-s.low)*low;high=s.high+(1-s.high)*high}
        static func *(l:Alpha,r:Alpha)->Alpha{Alpha(low:l.low*r.low, high:l.high*r.high)}
    }
    private struct Item { let layer:Layer; let marks:[(VectorShape,Rect)] }
    static func verify(_ seams:[NativeArtSeam],project:Project,ids:[String],anchors:[[String:[Int]]?]) throws {
        let active=Set(ids)
        guard !seams.isEmpty else {
            guard anchors.allSatisfy({$0==nil || $0?.isEmpty==true}) else {throw ArtRegistrationError("未登记的接点不能写入原画。")}
            return
        }
        try NativeArtSeam.check(seams,width:Int(project.canvasWidth),height:Int(project.canvasHeight))
        for (i,id) in ids.enumerated() {
            let assigned=seams.filter{$0.behind==id || $0.front==id}
            let declared=anchors[i] ?? [:]
            for s in assigned where declared[s.id] != [s.x,s.y] {
                throw s.reject("部件 "+id+" 需原样回显此精确坐标，并在该处画出相接的颜料。")
            }
            guard declared.count==assigned.count else {throw ArtRegistrationError("部件含计划未指定的接点。")}
        }
        guard seams.contains(where:{active.contains($0.behind) || active.contains($0.front)}) else{return}
        let items=project.layers.map{l in Item(layer:l,marks:(l.art?.shapes ?? []).map{($0,VectorArt.computeBounds([$0]))})}
        let masks=Dictionary(uniqueKeysWithValues:items.map{($0.layer.id,$0)})
        let paint=items.filter{$0.layer.tags.contains("art-master")}
        guard paint.count==ids.count else{throw ArtRegistrationError("原画层次与计划不一致。")}
        var budget=2_000_000
        for seam in seams {
            let fg=ids.firstIndex(of:seam.front)
            guard let bg=ids.firstIndex(of:seam.behind) else {
                if fg != nil {throw seam.reject("缺少应先绘制的后件。")};continue
            }
            if let fg,fg<=bg {throw seam.reject("保存的图层顺序与登记的前后关系相反。")}
            func alpha(_ i:Int)throws->Alpha{
                var a=try sample(paint[i],seam,&budget)
                if let mask=paint[i].layer.maskLayerID {
                    guard let item=masks[mask] else{throw seam.reject("找不到局部遮罩。")}
                    a=a * (try sample(item,seam,&budget))
                }
                return a
            }
            let rear=try alpha(bg)
            guard rear.low>=0.8 else{throw seam.reject("后件没有覆盖完整接点圆，或其遮罩/透明渐变使底色不足。")}
            let end=fg ?? paint.count
            var through=1.0
            for i in (bg+1)..<end {
                through *= 1-(try alpha(i)).high
                if rear.low*through<0.8 {throw seam.reject("中间部件 "+ids[i]+" 挡住了指定的底色接点。")}
            }
            if let fg {
                let top=try alpha(fg)
                guard top.low>=0.8 else{throw seam.reject("前件没有覆盖完整接点圆，或已被本部件的遮罩裁掉。")}
                through=1
                for i in (fg+1)..<paint.count {
                    through *= 1-(try alpha(i)).high
                    if top.low*through<0.8 {throw seam.reject("后添加的 "+ids[i]+" 覆盖了已登记的前件。")}
                }
            }
        }
    }

    private static func sample(_ item:Item,_ s:NativeArtSeam,_ budget:inout Int)throws->Alpha{
        let p=Vec2(Double(s.x),Double(s.y)),r=Double(s.radius)
        var a=Alpha()
        for (shape,box) in item.marks {
            budget-=1
            guard budget>=0 else{throw s.reject("接点几何计算预算已满，请减少此处重叠轮廓。")}
            if p.x+r<box.minX || p.x-r>box.maxX || p.y+r<box.minY || p.y-r>box.maxY {continue}
            var lo=HexColor.parse(shape.fillHex).a,hi=lo
            if let stops=shape.gradient?.stops {
                let alphas=stops.map{HexColor.parse($0.hex).a}
                lo=alphas.min() ?? 0; hi=alphas.max() ?? 0
            }
            let sw=shape.strokeHex == nil ? 0 : shape.strokeWidth/2
            guard (sw>0 || hi>0),shape.opacity>0 else{continue}
            // All native curves are subdivided to a control-polygon distance
            // of at most 1/8px to their chord. Conservative +/- .25px margin
            // also rejects borderline joins rather than certifying the wrong side.
            var d=Double.infinity,winding=0
            func edge(_ a:Vec2,_ b:Vec2){
                d=min(d,p.distanceToSegment(a,b))
                let cross=(b.x-a.x)*(p.y-a.y)-(p.x-a.x)*(b.y-a.y)
                if a.y<=p.y && b.y>p.y && cross>0 {winding+=1}
                if b.y<=p.y && a.y>p.y && cross<0 {winding-=1}
            }
            func spend()throws { budget-=1; if budget<0{throw s.reject("接点曲线过于复杂，已拒绝而非猜测。")} }
            func quadratic(_ a:Vec2,_ b:Vec2,_ c:Vec2,_ depth:Int)throws{
                try spend()
                if b.distanceToSegment(a,c)<=0.125 {edge(a,c);return}
                guard depth<16 else{throw s.reject("接点曲线误差无法收敛。")}
                let ab=(a+b)*0.5,bc=(b+c)*0.5,m=(ab+bc)*0.5
                try quadratic(a,ab,m,depth+1);try quadratic(m,bc,c,depth+1)
            }
            func cubic(_ a:Vec2,_ b:Vec2,_ c:Vec2,_ e:Vec2,_ depth:Int)throws{
                try spend()
                if max(b.distanceToSegment(a,e),c.distanceToSegment(a,e))<=0.125 {edge(a,e);return}
                guard depth<16 else{throw s.reject("接点曲线误差无法收敛。")}
                let ab=(a+b)*0.5,bc=(b+c)*0.5,ce=(c+e)*0.5,x=(ab+bc)*0.5,y=(bc+ce)*0.5,m=(x+y)*0.5
                try cubic(a,ab,x,m,depth+1);try cubic(m,y,ce,e,depth+1)
            }
            var v=Vec2.zero,start=Vec2.zero
            for cmd in shape.commands {
                try spend()
                switch cmd {
                case .move(let q):v=q;start=q
                case .line(let q):edge(v,q);v=q
                case let .quad(c,q):try quadratic(v,c,q,0);v=q
                case let .cubic(c1,c2,q):try cubic(v,c1,c2,q,0);v=q
                case .close:edge(v,start);v=start
                }
            }
            let margin=0.25
            let fillLow=winding != 0 && d>r+margin ? lo:0,fillHigh=winding != 0 || d<=r+margin ? hi:0
            let strokeAlpha=shape.strokeHex.map{HexColor.parse($0).a} ?? 0
            let strokeLow=d+r+margin<sw ? strokeAlpha:0,strokeHigh=d<=sw+r+margin ? strokeAlpha:0
            let l=max(fillLow,strokeLow)*shape.opacity
            let h=min(1.0,(fillHigh+strokeHigh)*shape.opacity)
            a.over(Alpha(low:l,high:h))
        }
        return a
    }
}
