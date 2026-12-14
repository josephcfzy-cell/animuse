import Foundation

/// Original editable scene: light bouncing on the harbour, moving boat,
/// gilded bell above a pier. Every silhouette and light is source artwork.
func harbour() throws -> Project {
    var p = Project(name:"听潮 · Lantern tide")
    p.canvasWidth=640; p.canvasHeight=360; p.duration=4; p.fps=24; p.loop=true
    p.backgroundHex="#07162B"; p.transparentBackground=false
    var rand=SeededRandom(seed:731)
    func dot(_ x:Double,_ y:Double,_ r:Double,_ col:String,_ a:Double=1) -> VectorShape {
        VectorShape(fillHex:col,commands:Shapes.circle(center:Vec2(x,y),r:r),opacity:a)
    }
    func pen(_ col:String,_ width:Double,_ path:[PathCommand],_ a:Double=1)-> VectorShape {
        VectorShape(fillHex:"#00000000",strokeHex:col,strokeWidth:width,commands:path,opacity:a)
    }
    func poly(_ col:String,_ points:[Vec2],_ a:Double=1) -> VectorShape {
        VectorShape(fillHex:col,commands:[.move(points[0])]+points.dropFirst().map{.line($0)}+[.close],opacity:a)
    }
    let mid=Vec2(320,180)
    let sky = Gradient(stops:[.init(offset:0,hex:"#081938"),.init(offset:0.40,hex:"#29689A"),
        .init(offset:0.59,hex:"#E5A197"),.init(offset:0.61,hex:"#315C82"),.init(offset:1,hex:"#02122D")],
        start:Vec2(0,0),end:Vec2(0,1))
    var scene=[VectorShape(fillHex:"#202F50",commands:Shapes.rect(Rect(center:mid,size:Vec2(736,416))),gradient:sky)]
    for _ in 0..<92 { scene.append(dot(rand.range(0,640),rand.range(0,146),rand.range(0.4,1.2),"#B3EFF8",rand.range(0.18,0.8))) }
    for i in (1...16).reversed() { scene.append(dot(443,93,32+Double(i)*3,"#FFDAA0",0.023)) }
    scene.append(dot(443,93,32,"#FFF3BF"))
    for _ in 0..<7 {
        let pt=Vec2(rand.range(364,440),rand.range(71,126))
        scene.append(pen("#CBC3B4",rand.range(0.5,2.0),[.move(pt),.line(pt+Vec2(rand.range(30,100),0))],0.5))
    }
    for j in 0..<3 {
        var pts=[Vec2(-45,238)]
        for i in -2...28 {
            let x=Double(i)*26
            let y=144+15*Double(j)+24*sin((x+58*Double(j))/76)+rand.range(-7,7)
            pts.append(Vec2(x,y))
        }
        pts.append(Vec2(740,225))
        scene.append(poly(["#547E97","#285377","#112E51"][j],pts))
    }
    for i in 0..<32 {
        let x=Double(i)*21, h=rand.range(10,39)
        scene.append(rect(x,218-h/2,22,h,"#112942"))
        scene.append(poly("#101E3D",[Vec2(x-14,219-h),Vec2(x,210-h),Vec2(x+14,219-h)]))
        for k in 0..<2 {
            let y=217-h+7*Double(k)
            scene.append(rect(x-2,y,rand.range(2,7),3,"#FFCD73"))
        }
        if i%3==1 {
            scene.append(dot(x+5,215,7,"#FFBF70",0.18))
            scene.append(dot(x+5,215,3,"#FFE699"))
        }
    }
    for _ in 0..<170 {
        let x=rand.range(-5,650), y=rand.range(225,365)
        let reflection = abs(x-442)<rand.range(17,110)
        let color = reflection ? "#FFDF99":"#88C7E7"
        scene.append(pen(color,rand.range(0.4,2),[.move(Vec2(x,y)), .line(Vec2(x+rand.range(3,37),y))],rand.range(0.06,reflection ? 0.68:0.34)))
    }
    p.layers.append(layer("01 · 港湾",18,scene))
    var boat=[poly("#0A1831",[Vec2(365,263),Vec2(493,260),Vec2(473,276),Vec2(380,276)])]
    boat.append(poly("#CF6249",[Vec2(420,159),Vec2(414,254),Vec2(374,254),Vec2(376,205)]))
    boat.append(poly("#FFAC71",[Vec2(426,161),Vec2(483,252),Vec2(428,254)]))
    boat.append(pen("#402242",2,[.move(Vec2(423,152)),.line(Vec2(423,266))]))
    for j in 0..<4 {
        let f=Double(j)/4
        boat.append(pen("#762F3B",1.2,[.move(Vec2(423,182+f*72)),.line(Vec2(439+f*43,182+f*72))]))
    }
    boat.append(dot(423,152,4,"#FFF397"))
    boat.append(dot(423,152,12,"#FFE190",0.25))
    var barque=layer("02 · 归帆",18,boat,order:1)
    barque.pivot=Vec2(423,264)
    for k in 0...4 {
        let t=Double(k), a=k%2==0 ? -1.0:1.0
        barque.anim.y.setKey(time:t,value:2*a,easing:.easeInOut)
        barque.anim.rotation.setKey(time:t,value:1.6*a,easing:.easeInOut)
    }
    barque.anim.x.setKey(time:0,value:14,easing:.easeInOut)
    barque.anim.x.setKey(time:2,value:-14,easing:.easeInOut)
    barque.anim.x.setKey(time:4,value:14,easing:.easeInOut)
    p.layers.append(barque)

    var wire=[pen("#181833",2.3,[.move(Vec2(-20,6)),.quad(control:Vec2(302,103),to:Vec2(670,-37))])]
    let bulbs=["#FC7862","#FFF8A5","#78F8EE","#FFD18D"]
    for j in 0..<13 {
        let t=(Double(j)+0.5)/13,u=1-t
        let x = -20*u*u + 604*u*t + 670*t*t
        let y=6*u*u+206*u*t-37*t*t, r=rand.range(4,8)
        wire.append(rect(x,y+4,5,8,"#071530"))
        wire.append(dot(x,y+11,r*2.2,bulbs[j%4],0.16))
        wire.append(dot(x,y+11,r,bulbs[j%4]))
        wire.append(dot(x-1,y+9,r*0.48,"#FFFAD7",0.7))
    }
    p.layers.append(layer("03 · 灯串",2.5,wire,order:2))
    let center=Vec2(157,163)
    let globe=Gradient(stops:[.init(offset:0,hex:"#FFF4A8"),.init(offset:0.35,hex:"#FFAE47"),
        .init(offset:0.80,hex:"#FC643D"),.init(offset:1,hex:"#AC2332")],
        start:Vec2(0.43,0.51),end:Vec2(0.43,0.51),radial:true,radius:0.54)
    var lantern=[pen("#351A2C",3,[.move(Vec2(157,14)),.line(Vec2(157,104))]),
                 dot(157,94,8,"#BA8442"),dot(157,94,5,"#192546")]
    for j in (1...13).reversed() { lantern.append(dot(157,166,64+Double(j)*2.8,"#FE963D",0.012)) }
    lantern.append(VectorShape(fillHex:"#F2673D",commands:Shapes.ellipse(center:center,rx:68,ry:64),gradient:globe))
    for j in -4...4 {
        let d=Double(j)*4.4
        lantern.append(pen("#8B2F22",1.45,[.move(Vec2(157+d,102)),.cubic(c1:Vec2(157+d*4.6,128),c2:Vec2(157+d*4.6,197),to:Vec2(157+d,224))],0.38))
    }
    for j in -6...6 {
        let dy=Double(j)*8
        let rx=68*sqrt(1-pow(dy/64,2))
        lantern.append(pen("#FFE18B",0.75,[.move(Vec2(157-rx,163+dy)),.quad(control:Vec2(157,163+dy*1.18),to:Vec2(157+rx,163+dy))],0.52))
    }
    for y in [102.0,224.0] {
        lantern.append(rect(157,y,53,10,"#562337"))
        lantern.append(rect(157,y-3,56,2,"#F4C270"))
        lantern.append(rect(157,y+3,55,1,"#F4C270"))
    }
    lantern.append(dot(157,163,28,"#C74032"))
    lantern.append(dot(157,163,26,"#FFDF7B"))
    lantern.append(dot(157,163,24,"#BF3B35"))
    for j in 0..<8 {
        let a=Double(j)*Double.pi/4
        let pt=center+Vec2(12*cos(a),12*sin(a))
        lantern.append(dot(pt.x,pt.y,6,"#FFE994"))
    }
    lantern.append(dot(157,163,7,"#FFAD57"))
    lantern.append(dot(157,163,4,"#FFF2BC"))
    lantern.append(rect(157,239,4,22,"#E59754"))
    lantern.append(dot(157,250,7,"#BE3731"))
    for j in 0..<15 {
        let x=Double(j-7)
        lantern.append(pen(j%3==0 ? "#FFA037":"#D83B37",1.85,[.move(Vec2(157+x*0.36,253)),.quad(control:Vec2(161+x,275),to:Vec2(153+1.3*x,rand.range(296,302)))]))
    }
    var lamp=layer("04 · 流苏",2.5,lantern,order:3)
    lamp.pivot=Vec2(157,14)
    for i in 0...4 { lamp.anim.rotation.setKey(time:Double(i),value:i%2==0 ? -3:3,easing:.easeInOut) }
    p.layers.append(lamp)
    p.camera.multiplane=MultiplaneCamera(aperture:0,perspective:0)
    let positions:[(Double,Double)]=[(0,2.5),(0.55,2.5),(1.25,4.5),(1.75,18),(2.40,18),(2.90,5.5),(3.60,2.5),(4,2.5)]
    for (time,z) in positions { p.camera.multiplane?.focus.setKey(time:time,value:z,easing:.easeInOut) }
    try PhotographicDepthEdit.apply(.lens(focalMM:118,fNumber:2.2,sensorMM:36),in:&p)
    try PhotographicDepthEdit.apply(.iris(blades:6,angle:0,squeeze:1.45),in:&p)
    return p
}
