import Foundation

/// Original, editable demonstration: the closed rail itself breathes while the
/// two fish counterpose their tails and follow the same changing water current.
func tide() throws -> Project {
    var p = Project(name: "月汐 · Moon Tide")
    p.canvasWidth = 640; p.canvasHeight = 360; p.fps = 24; p.duration = 6; p.loop = true
    p.transparentBackground = false; p.backgroundHex = "#091B30"
    let mid = Vec2(320,180), tau = Double.pi * 2
    let clear = "#00000000"
    func stroke(_ c: String,_ width: Double,_ cmds: [PathCommand],_ alpha: Double = 1) -> VectorShape {
        VectorShape(fillHex: clear,strokeHex:c,strokeWidth:width,commands:cmds,opacity:alpha)
    }
    func dot(_ pt:Vec2,_ radius:Double,_ hex:String,_ alpha:Double = 1) -> VectorShape {
        VectorShape(fillHex:hex,commands:Shapes.circle(center:pt,r:radius),opacity:alpha)
    }
    func arc(_ center:Vec2,_ radius:Double,_ a:Double,_ end:Double,_ steps:Int = 24) -> [PathCommand] {
        let pts=(0...steps).map { i in center + Vec2(radius,0).rotated(by:a+(end-a)*Double(i)/Double(steps)) }
        return PathBuilder.polygonPath(pts,closed:false)
    }
    func leaf(_ origin:Vec2,_ length:Double,_ width:Double,_ angle:Double) -> [PathCommand] {
        let path: [PathCommand] = [.move(.zero),
            .cubic(c1:Vec2(length*0.25,-width),c2:Vec2(length*0.55,-width*0.8),to:Vec2(length,0)),
            .cubic(c1:Vec2(length*0.62,width*0.75),c2:Vec2(length*0.32,width),to:.zero),.close]
        return VectorArt.transformed(path,by:.translation(origin) * .rotation(radians:angle))
    }
    func pulse(_ l: inout Layer,_ lo:Double,_ hi:Double) {
        for i in 0...4 { l.anim.opacity.setKey(time:Double(i)*1.5,value:i%2 == 0 ? lo : hi,easing:.easeInOut) }
    }
    var rng=SeededRandom(seed:5107)
    let backdrop=Gradient(stops:[.init(offset:0,hex:"#288B87"),.init(offset:0.45,hex:"#0D5363"),
                                 .init(offset:0.8,hex:"#0D2B44"),.init(offset:1,hex:"#08172C")],
                          start:Vec2(0.5,0.49),end:Vec2(0.5,0.49),radial:true,radius:0.73)
    var water = [VectorShape(fillHex:"#091B30",commands:Shapes.rect(Rect(center:mid,size:Vec2(640,360))),gradient:backdrop)]
    for i in 0..<32 {
        let start=rng.range(0,tau)
        let path=arc(mid,Double(i)*8.3+44,start,start+rng.range(0.4,2.8),55)
        water.append(stroke(i%3 == 0 ? "#9FF3DE" : "#459297",rng.range(0.35,1.5),path,rng.range(0.07,0.26)))
    }
    for _ in 0..<126 {
        let pt=Vec2(rng.range(5,635),rng.range(0,360))
        water.append(dot(pt,rng.range(0.2,1.1),"#B2E1D9",rng.range(0.12,0.62)))
    }
    p.layers.append(drawing("01 · 深潭",water,mid,1))
    var glints = [VectorShape]()
    for i in 0..<26 {
        let pt=Vec2(rng.range(54,585),rng.range(20,340)), r=rng.range(1.1,2.6)
        glints.append(dot(pt,r*2.2,"#E8F5B3",0.05))
        glints.append(dot(pt,r*0.5,"#FFE9A5",0.86))
        if i%3==1 {
            glints.append(stroke("#FFE6A2",0.7,[.move(pt-Vec2(0,2*r)),.line(pt+Vec2(0,2*r)),
                              .move(pt-Vec2(1.35*r,0)),.line(pt+Vec2(1.35*r,0))],0.8))
        }
    }
    var dust=drawing("02 · 金箔",glints,mid,3)
    pulse(&dust,1,0.35);p.layers.append(dust)
    var moon = [VectorShape]()
    for i in (1...18).reversed() { moon.append(dot(mid,37+Double(i)*3.8,"#FEF2B3",0.025)) }
    moon.append(dot(mid,36.5,"#FFE598"))
    moon.append(dot(mid+Vec2(-0.4,-0.3),35.8,"#FFF6BF"))
    for j in 0..<6 {
        let angle = Double(j) * tau / 6
        let start = angle + 0.05
        moon.append(stroke("#FFEAB2",0.86,arc(mid,42+Double(j%2)*7,start,start+0.8),0.64))
    }
    for j in 0..<14 {
        let y=Double(j*4)-24, x=mid.x + rng.range(-34,22)
        let from=Vec2(x,mid.y+y), to=from + Vec2(rng.range(5,38),0)
        moon.append(stroke("#14777E",rng.range(0.45,1.8),[.move(from),.line(to)],0.25))
    }
    p.layers.append(drawing("03 · 浮月",moon,mid,4))
    for i in 0..<3 {
        var wave=drawing("04 · 涟漪 \(i+1)",[stroke("#FFD991",0.6,Shapes.circle(center:mid,r:49),0.7)],mid,5+i)
        for k in 0...6 {
            let time=Double(k),phase=Double((k+i)%3)/3
            wave.anim.scaleX.setKey(time:time,value:1+phase,easing:.linear)
            wave.anim.scaleY.setKey(time:time,value:1+phase,easing:.linear)
            wave.anim.opacity.setKey(time:time,value:phase==0 ? 0 : 0.38*(1-phase),easing:.linear)
        }
        p.layers.append(wave)
    }
    func route(_ delta: Double) -> VectorArt {
        let pts=(0..<12).map { i -> Vec2 in
            let a=Double(i)*tau/12-Double.pi/2
            let x=mid.x+(188+7*delta)*cos(a)+14*sin(2*a)
            let y=mid.y+(110+9*delta)*sin(a)+13*cos(2*a+delta)
            return Vec2(x,y)
        }
        return VectorArt(shapes:[stroke("#FF3B7C",1.2,PathBuilder.smoothPath(pts,closed:true,tension:0.54))])
    }
    let base=route(0)
    var guide=Layer(name:"05 · 潮线",kind:.vector,order:8,visible:false,art:base,pivot:mid,bounds:base.bounds)
    for j in 0...4 { try guide.keyVectorArt(route(sin(Double(j)*Double.pi/2)),at:1.5*Double(j),easing:.easeInOut) }
    p.layers.append(guide)
    for j in 0...1 {
        var fish = [VectorShape]()
        let pearl = j == 1
        let pale=pearl ? "#DCF7F1" : "#FFD489", saffron=pearl ? "#7ACBC9" : "#F48133"
        let red=pearl ? "#1C677F" : "#D13524", coral=pearl ? "#4294AF" : "#FF5C31"
        let fin=pearl ? "#BDE5DE" : "#FFAC62"
        let body:[PathCommand]=[.move(Vec2(-46,0)),.cubic(c1:Vec2(-24,-4),c2:Vec2(-14,-17),to:Vec2(10,-17)),
            .cubic(c1:Vec2(31,-17),c2:Vec2(45,-9),to:Vec2(46,0)),
            .cubic(c1:Vec2(45,9),c2:Vec2(31,17),to:Vec2(10,17)),
            .cubic(c1:Vec2(-14,17),c2:Vec2(-24,4),to:Vec2(-46,0)),.close]
        for side in [-1.0,1.0] {
            let flip=AffineTransform.scale(1,side)
            let tail:[PathCommand]=[.move(Vec2(-36,0)),.cubic(c1:Vec2(-55,-5),c2:Vec2(-63,-32),to:Vec2(-97,-28)),
                .cubic(c1:Vec2(-82,-22),c2:Vec2(-81,-3),to:Vec2(-62,1)),
                .quad(control:Vec2(-53,3),to:Vec2(-36,0)),.close]
            fish.append(VectorShape(fillHex:fin,commands:VectorArt.transformed(tail,by:flip),opacity:0.82))
            for c in 0..<5 {
                let y=Double(c)*2.9
                fish.append(stroke(pale,0.65,VectorArt.transformed([.move(Vec2(-41,0)),
                    .cubic(c1:Vec2(-70,-y),c2:Vec2(-70,-20),to:Vec2(-89+y,-26+y))],by:flip),0.69))
            }
            fish.append(VectorShape(fillHex:pale,commands:leaf(Vec2(17,11*side),39,13,side*2.45),opacity:0.9))
            fish.append(shape(saffron,leaf(Vec2(15,12*side),27,8,side*2.40)))
            fish.append(VectorShape(fillHex:fin,commands:leaf(Vec2(-18,7*side),23,7,side*2.49),opacity:0.88))
            for c in 0..<4 {
                let a=side*(2.23+Double(c)*0.13)
                let u=Vec2(16,12*side)
                fish.append(stroke(pale,0.65,[.move(u),.line(u+Vec2(28,0).rotated(by:a))],0.76))
            }
        }
        fish.append(VectorShape(fillHex:pale,commands:body,gradient:Gradient(fromHex:pale,toHex:saffron,angleDeg:92)))
        fish.append(shape(coral,[.move(Vec2(-44,0)),.cubic(c1:Vec2(-22,-3),c2:Vec2(-10,-21),to:Vec2(15,-12)),
            .quad(control:Vec2(5,-9),to:Vec2(19,-3)),.quad(control:Vec2(6,7),to:Vec2(-1,2)),
            .quad(control:Vec2(-10,-3),to:Vec2(-18,6)),.close]))
        fish.append(shape(red,[.move(Vec2(-32,1)),.quad(control:Vec2(-15,2),to:Vec2(-15,-8)),
            .cubic(c1:Vec2(-9,-11),c2:Vec2(-8,3),to:Vec2(-2,7)),.quad(control:Vec2(-16,9),to:Vec2(-32,1)),.close]))
        fish.append(shape(pearl ? "#F0884B" : "#FFF0BB",Shapes.ellipse(center:Vec2(31,-1),rx:9,ry:7.8)))
        fish.append(shape(pearl ? "#D64F37" : "#EB462A",Shapes.ellipse(center:Vec2(31,-2),rx:6,ry:4.5)))
        for side in [-1.0,1.0] {
            let eye=Vec2(34,9*side)
            fish.append(dot(eye,3.9,"#FFDC8B"));fish.append(dot(eye,2.7,"#122236"));fish.append(dot(eye+Vec2(0.6,-0.8),0.95,"#FFFADC"))
            fish.append(stroke(red,0.95,[.move(Vec2(24,3*side)),.quad(control:Vec2(15,9*side),to:Vec2(20,14*side))],0.95))
            fish.append(stroke(pale,0.8,[.move(Vec2(43,2*side)),.quad(control:Vec2(55,7*side),to:Vec2(51,13*side))],0.93))
            for k in 0..<5 {
                let x=Double(k)*7-16
                fish.append(stroke(pale,0.75,[.move(Vec2(x,3*side)),.quad(control:Vec2(x-5,6*side),to:Vec2(x-1,9*side))],0.71))
            }
        }
        fish.append(stroke("#FFF0A3",1.1,[.move(Vec2(-33,0)),.quad(control:Vec2(-7,-5),to:Vec2(16,-1))],0.89))
        var koi = drawing(pearl ? "07 · 银鳞" : "06 · 朱鲤",fish,.zero,12+j)
        let scale=pearl ? 0.9 : 1.1
        koi.anim.scaleX.setKey(time:0,value:scale)
        koi.anim.scaleY.setKey(time:0,value:scale)
        let original=koi.art!
        let positions=PointEditing.points(in:original).map(\.position)
        for idx in 0...18 {
            let phase=(Double(idx)+(pearl ? 1 : 0))*Double.pi
            let swim=positions.map { pt -> Vec2 in
                let q=max(0,min(1,(-pt.x-12)/77))
                return pt+Vec2(0,11*q*q*cos(phase+q))
            }
            try koi.keyVectorArt(original.replacingPositions(swim)!,at:Double(idx)/3,easing:.easeInOut)
        }
        var shadow=drawing("影 · "+koi.name,[VectorShape(fillHex:"#07142F",commands:body,opacity:0.38)],.zero,10+j)
        shadow.anim.scaleX=koi.anim.scaleX;shadow.anim.scaleY=koi.anim.scaleY
        shadow.anim.y.setKey(time:0,value:9)
        shadow.anim.x.setKey(time:0,value:-3)
        p.layers.append(shadow); p.layers.append(koi)
        let offset=pearl ? 0.945 : 0.445
        try bind(shadow,guide,in:&p,end:6,from:offset,to:offset+1,bend:true)
        try bind(koi,guide,in:&p,end:6,from:offset,to:offset+1,bend:true)
    }
    var pads = [VectorShape]()
    for (x,y,r) in [(25.0,14.0,80.0),(99,23,37),(30,102,38),(595,321,83),(516,350,39),(620,238,33),(-7,321,53),(649,16,64)] {
        let pt=Vec2(x,y)
        let angle=rng.range(-1.3,1.3)+(x>320 ? Double.pi:0)
        let edge=arc(pt,r,angle+0.23,angle+tau-0.08,48)+[.line(pt),.close]
        pads.append(VectorShape(fillHex:"#07152D",commands:VectorArt.transformed(edge,by:.translation(Vec2(-4,9))),opacity:0.66))
        pads.append(VectorShape(fillHex:"#2B766B",strokeHex:"#6CB196",strokeWidth:0.78,commands:edge,
                                gradient:Gradient(fromHex:"#266F66",toHex:"#103947",angleDeg:angle*Angle.rad2deg)))
        for j in 1...10 {
            let v=Vec2(r*0.96,0).rotated(by:angle+Double(j)*tau/11)
            pads.append(stroke("#79B38B",0.72,[.move(pt),.quad(control:pt+v*0.6+v.perpendicular*0.1,to:pt+v)],0.45))
        }
        pads.append(stroke("#FFEFA1",1.1,arc(pt,r*0.94,angle+0.55,angle+2.5),0.48))
    }
    for (pt,r) in [(Vec2(71,75),27.0),(Vec2(567,302),21.0)] {
        pads.append(dot(pt+Vec2(0,3),r,"#052136",0.44))
        for i in 0..<12 {
            let a=Double(i)*tau/12
            pads.append(shape(i%2==0 ? "#FFF5D7" : "#EDB595",leaf(pt,r,0.35*r,a)))
        }
        for i in 0..<8 { pads.append(shape("#FFF3A8",leaf(pt,r*0.6,r*0.22,Double(i)*tau/8+0.14))) }
        pads.append(dot(pt,r*0.19,"#F6A339"))
        for i in 0..<6 { pads.append(dot(pt+Vec2(r*0.14,0).rotated(by:Double(i)*tau/6),1,"#FFF7B3")) }
    }
    p.layers.append(drawing("08 · 睡莲",pads,mid,16))
    return p
}
