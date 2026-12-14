
// Original editable example: a moonlit paper-cut koi, drawn entirely from
// paths. Independent steering and breathing dials share the tail, fins and
// body. No video, spritesheets, images, baked point keys or external links.
func makeKoi() throws -> Project {
    var p = stage("月下锦鲤 · 双向智能骨骼")
    p.canvasWidth = 800; p.canvasHeight = 450; p.duration = 3
    p.backgroundHex = "#09202F"
    let water = Gradient(stops: [.init(offset: 0, hex: "#176071"), .init(offset: 0.62, hex: "#0B384C"),
                                 .init(offset: 1, hex: "#081E33")],
                         start: Vec2(0.62,0.4), end: Vec2(0.62,0.4), radial: true, radius: 0.6)
    p.backgroundGradient = water
    var seed = SeededRandom(seed: 853)
    var stage: [VectorShape] = [], fish: [VectorShape] = [], air: [VectorShape] = []
    func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: String, _ alpha: Double = 1) -> VectorShape {
        VectorShape(fillHex: color, commands: Shapes.ellipse(center: Vec2(x,y), rx: w, ry: h), opacity: alpha)
    }
    func path(_ color: String, _ cmds: [PathCommand], _ gradient: Gradient? = nil, _ alpha: Double = 1) -> VectorShape {
        VectorShape(fillHex: color, commands: cmds, opacity: alpha, gradient: gradient)
    }
    func line(_ color: String, _ width: Double, _ cmds: [PathCommand], _ alpha: Double = 1) -> VectorShape {
        VectorShape(fillHex: "#00000000", strokeHex: color, strokeWidth: width, commands: cmds, opacity: alpha)
    }
    func arc(_ x: Double,_ y: Double,_ w: Double,_ h: Double) -> [PathCommand] {
        [.move(Vec2(x-w,y)), .cubic(c1:Vec2(x-w*0.7,y+h), c2:Vec2(x+w*0.55,y+h), to:Vec2(x+w,y))]
    }
    // Floating moon, etched ripples, and sparse paper flecks.
    for i in 0...7 {
        let r = 156.0 - 7.5*Double(i)
        stage.append(oval(545,173,r,r,"#FFDFA0",0.025))
    }
    stage.append(oval(545,173,97,97,"#FFDF9B"))
    stage.append(oval(546,171,91,91,"#FFF2C7"))
    for n in 0..<8 {
        let r = Double(n)
        stage.append(line("#FFDD98", n == 2 ? 1.8 : 0.8, Shapes.ellipse(center:Vec2(545,174),rx:104+r*19,ry:104+r*18),0.25-r*0.025))
    }
    for n in 0..<21 {
        let t = Double(n)
        stage.append(line("#8DD8C4", n % 4 == 0 ? 1.4 : 0.65,
                          [.move(Vec2(-20,42+t*12)),
                           .cubic(c1:Vec2(130,30+t*15), c2:Vec2(245,128+t*13), to:Vec2(402,60+t*14)),
                           .cubic(c1:Vec2(560,-5+t*15), c2:Vec2(690,60+t*16), to:Vec2(825,38+t*13))], 0.14))
    }
    for n in 0..<122 {
        let r = seed.range(0.55, n%8 == 0 ? 3.25 : 1.45)
        stage.append(oval(seed.range(0,800),seed.range(0,450),r,r,"#F9E7A4",seed.range(0.15,0.65)))
    }
    for n in 0..<11 {
        stage.append(line("#5DA9AC", 1.4, arc(365,315+Double(n)*5,232+Double(n)*12,63),0.18))
    }
    stage.append(oval(432,333,194,15,"#041A2A",0.24))
    let gold = "#FFDF93", white = "#FFF1D7", red = "#ED5341", navy = "#152D42"
    let silk = Gradient(fromHex:"#FFF6DC",toHex:"#F08B50",angleDeg:74)
    let fire = Gradient(fromHex:"#FF903D",toHex:"#B92837",angleDeg:100)
    let pearl = Gradient(fromHex:"#FFFCEC",toHex:"#EFBA86",angleDeg:92)
    // Paired forked silk tail and independent fin rays.
    fish.append(path(white,[
        .move(Vec2(280,235)), .cubic(c1:Vec2(198,223),c2:Vec2(212,121),to:Vec2(93,134)),
        .cubic(c1:Vec2(145,155),c2:Vec2(104,229),to:Vec2(179,240)),
        .cubic(c1:Vec2(126,249),c2:Vec2(130,315),to:Vec2(84,339)),
        .cubic(c1:Vec2(205,344),c2:Vec2(205,263),to:Vec2(280,255)),.close],silk))
    fish.append(path(red,[
        .move(Vec2(264,243)), .cubic(c1:Vec2(201,239),c2:Vec2(178,172),to:Vec2(128,151)),
        .cubic(c1:Vec2(168,192),c2:Vec2(126,223),to:Vec2(216,242)),
        .cubic(c1:Vec2(151,263),c2:Vec2(192,290),to:Vec2(115,324)),
        .cubic(c1:Vec2(208,302),c2:Vec2(223,254),to:Vec2(264,251)),.close], fire))
    for side in [-1.0,1.0] {
        for j in 0..<7 {
            let n = Double(j)
            fish.append(line(white,1.2,[
                .move(Vec2(257,244+side*n)),
                .cubic(c1:Vec2(194,240+side*(9+n*1.7)),c2:Vec2(190-n*7,243+side*(39+n*4)),to:Vec2(163-n*8,242+side*(57+n*6)))],0.6))
        }
    }
    fish.append(path(red,[.move(Vec2(317,206)),
                           .cubic(c1:Vec2(356,183),c2:Vec2(336,139),to:Vec2(326,129)),
                           .cubic(c1:Vec2(387,118),c2:Vec2(439,145),to:Vec2(472,188)),.close],fire))
    for i in 0..<8 {
        let j = Double(i)
        fish.append(line(gold,1.2,[.move(Vec2(349+j*13,192)),
            .quad(control:Vec2(359+j*10,151),to:Vec2(340+j*12,133+0.73*j*j))],0.8))
    }
    let body: [PathCommand] = [
        .move(Vec2(218,243)),
        .cubic(c1:Vec2(335,238),c2:Vec2(345,153),to:Vec2(490,165)),
        .cubic(c1:Vec2(578,172),c2:Vec2(606,192),to:Vec2(641,225)),
        .quad(control:Vec2(655,233),to:Vec2(629,239)),
        .quad(control:Vec2(655,246),to:Vec2(625,254)),
        .cubic(c1:Vec2(566,295),c2:Vec2(444,313),to:Vec2(360,276)),
        .cubic(c1:Vec2(294,255),c2:Vec2(262,246),to:Vec2(218,249)), .close]
    fish.append(path(white,body,pearl))
    fish.append(line(gold,1.7,body))
    fish.append(path(red,[
        .move(Vec2(227,245)), .cubic(c1:Vec2(335,227),c2:Vec2(385,152),to:Vec2(502,172)),
        .cubic(c1:Vec2(459,182),c2:Vec2(523,228),to:Vec2(456,247)),
        .cubic(c1:Vec2(414,269),c2:Vec2(374,215),to:Vec2(357,247)),
        .cubic(c1:Vec2(324,278),c2:Vec2(294,239),to:Vec2(227,245)),.close],fire))
    fish.append(path(red,[
        .move(Vec2(519,173)), .cubic(c1:Vec2(567,178),c2:Vec2(610,202),to:Vec2(631,221)),
        .cubic(c1:Vec2(582,209),c2:Vec2(572,260),to:Vec2(538,245)),
        .cubic(c1:Vec2(506,231),c2:Vec2(544,213),to:Vec2(519,173)), .close],fire))
    for (x,y,r) in [(371.0,216.0,12.0),(403,192,7),(418,201,4),(476,203,12),(479,221,7),(553,260,5)] {
        fish.append(oval(x,y,r,r*0.74,navy,0.9))
    }
    for row in 0..<5 {
        for col in 0..<10 {
            let x = 326.0+16*Double(col)+(row%2 == 0 ? 0.0 : 8.0)
            let y = 229-Double(col)*3.2+Double(row)*9.5
            fish.append(line(white,1.1,[.move(Vec2(x,y)),.quad(control:Vec2(x-13,y+7),to:Vec2(x,y+12))],0.55))
        }
    }
    fish.append(line("#D8643D",2.8,[.move(Vec2(549,197)),.cubic(c1:Vec2(505,223),c2:Vec2(526,260),to:Vec2(548,262))]))
    fish.append(line(white,2,[.move(Vec2(555,195)),.cubic(c1:Vec2(516,214),c2:Vec2(523,247),to:Vec2(552,258))],0.76))
    fish.append(oval(586,216,16,16,"#FFE196"))
    fish.append(oval(586,216,12,12,navy))
    fish.append(oval(591,212,4.2,4.2,white))
    fish.append(line(navy,2,[.move(Vec2(626,239)),.quad(control:Vec2(611,241),to:Vec2(613,232))]))
    fish.append(line(gold,1.8,[.move(Vec2(630,249)),.cubic(c1:Vec2(692,224),c2:Vec2(638,300),to:Vec2(686,292))]))
    fish.append(line(gold,1.8,[.move(Vec2(639,233)),.cubic(c1:Vec2(690,249),c2:Vec2(665,202),to:Vec2(720,214))]))
    // Foreground fan: a distinct pressure envelope from the steering sweep.
    let fin = fish.count
    fish.append(path(white,[.move(Vec2(521,252)),.cubic(c1:Vec2(457,240),c2:Vec2(456,311),to:Vec2(396,333)),
                            .cubic(c1:Vec2(466,355),c2:Vec2(529,298),to:Vec2(521,252)),.close],silk))
    fish.append(path(red,[.move(Vec2(518,254)),.cubic(c1:Vec2(480,245),c2:Vec2(453,317),to:Vec2(429,329)),
                          .cubic(c1:Vec2(472,333),c2:Vec2(517,283),to:Vec2(518,254)),.close],fire))
    for j in 0..<8 {
        let v = Double(j)
        fish.append(line(white,1.1,[.move(Vec2(516-v,258)),.quad(control:Vec2(506-v*6,303),to:Vec2(486-v*10,309+v*4))],0.75))
    }
    for _ in 0..<17 {
        let x = seed.range(652,756), y = seed.range(68,215), r = seed.range(2,7)
        air.append(line("#95F4F1",1,Shapes.circle(center:Vec2(x,y),r:r),0.67))
        air.append(oval(x-r*0.32,y-r*0.52,r*0.23,r*0.19,"#FFF9DA",0.9))
    }
    let hero = drawing("锦鲤 · 双轨修形",fish,order:1)
    let bubbles = drawing("气泡",air,order:2)
    p.layers = [drawing("水月", stage),hero,bubbles]
    let turn = Bone(name:"摆尾",head:Vec2(80,380),length:58)
    let fan = Bone(name:"展鳍",head:Vec2(235,380),length:58)
    p.bones = [turn,fan]
    let art = hero.art!
    let points = PointEditing.points(in:art)
    for sign in [-1.0,1.0] {
        for amount in [0.5,1.0] {
            let shape = points.map { point -> Vec2 in
                let v = point.position
                let s = min(1,max(0,(455-v.x)/360))
                let dy = sign * (99*s*s - 12*s) * amount
                let dx = (219-v.x)*s*amount*amount*0.17
                return v + Vec2(dx,dy)
            }
            try p.setSmartShape(layerID:hero.id,driver:turn.id,angle:55*sign*amount,shape:art.replacingPositions(shape)!)
        }
        let open = points.map { point -> Vec2 in
            let v = point.position
            if point.ref.shape >= fin { return Vec2(518,254) + (v-Vec2(518,254)).rotated(by:sign*0.38) }
            let scale = max(0,min(1,(548-v.x)/335))
            return v + Vec2(0,(v.y-242)*scale*sign*0.16)
        }
        try p.setSmartShape(layerID:hero.id,driver:fan.id,angle:40*sign,shape:art.replacingPositions(open)!)
        try p.setSmartChannel(target:hero.id,driver:turn.id,property:.layerRotation,angle:55*sign,delta:sign*3)
        try p.setSmartChannel(target:hero.id,driver:fan.id,property:.layerX,angle:40*sign,delta:sign*15)
        try p.setSmartChannel(target:bubbles.id,driver:fan.id,property:.layerY,angle:40*sign,delta:sign*10)
    }
    for i in 0...12 {
        let t = Double(i)/4
        try p.keySmartDriver(driver:turn.id,angle:55*sin(4*Double.pi*t/3),time:t)
        try p.keySmartDriver(driver:fan.id,angle:40*cos(2*Double.pi*t/3),time:t)
    }
    return p
}
let moon = try makeKoi()
check(moon.layers[1].smartShapes?.count == 2 && !moon.layers[1].hasPointKeys)
check(moon.layers[1].smartShapes?[0].stops.count == 4)
try publish(moon,"Moon-Koi",frames:[0,12,24,36,48,60])
print("PASS Moon-Koi 800 × 450 / 24 fps, 2 signed dials, 6 shape stops, \(PointEditing.points(in:moon.layers[1].art!).count) editable points")
