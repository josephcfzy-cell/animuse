/// Original miniature film board for the acceptance fixture. Authored entirely
/// through the production brush and editable vector tools, no raster backdrop.
func crescent() throws -> Project {
    var p = Project(name:"候月 · Moon Watch")
    p.canvasWidth = 640; p.canvasHeight = 400; p.duration = 4; p.fps = 24
    p.transparentBackground = true
    func flat(_ name:String,_ path:[PathCommand],_ ink:String,_ end:String? = nil) {
        let paint = VectorShape(fillHex:ink,commands:path,gradient:end.map {
            Gradient(stops:[.init(offset:0,hex:ink),.init(offset:1,hex:$0)],start:Vec2(0,0),end:Vec2(0,1))
        })
        let art = VectorArt(shapes:[paint])
        p.layers.append(Layer(name:name,kind:.vector,order:p.maxOrder+10,art:art,pivot:art.bounds.center,bounds:art.bounds))
    }
    func sweep(_ name:String,_ tip:VectorBrush.Tip,_ points:[Vec2],_ width:Double,_ ink:String,
               _ pressure:[Double] = [],_ angle:Double = 0,_ layer:UUID? = nil,
               alpha:Double = 1,mask:String? = nil) throws -> UUID {
        let id = try VectorBrush.apply(layerID:layer,tip:tip,points:points,pressure:pressure,width:width,color:ink,
                                       spacing:1,angle:angle,seed:p.layers.count+7,texture:mask,in:&p)
        if layer == nil, let idx = p.layerIndex(id) {
            p.layers[idx].name = name
            if alpha != 1 { p.layers[idx].anim.opacity.keys = [.init(time:0,value:alpha)] }
        }
        return id
    }
    func wave(_ id:UUID,_ x:Double = 0,_ y:Double = 0,_ roll:Double = 0) {
        guard let i = p.layerIndex(id) else { return }
        func cycle(_ delta:Double)->[Keyframe] {
            [.init(time:0,value:0,easing:.easeInOut),.init(time:2,value:delta,easing:.easeInOut),
             .init(time:4,value:0,easing:.easeInOut)]
        }
        if x != 0 { p.layers[i].anim.x.keys = cycle(x) }
        if y != 0 { p.layers[i].anim.y.keys = cycle(y) }
        if roll != 0 { p.layers[i].anim.rotation.keys = cycle(roll) }
    }
    let night = "#0E1C32", cat = "#081329", gold = "#FFDF98", edge = "#FFB57F"
    flat("暮色",Shapes.rect(Rect(minX:-4,minY:-4,maxX:644,maxY:245)),"#11284A","#61ADC0")
    let moon = try sweep("月牙 · 融合笔与矢量擦除",.blob,[Vec2(432,112)],145,gold)
    _ = try sweep("",.eraser,[Vec2(464,87)],132,gold,[],0,moon)
    let stamps = "00011000"+"00022000"+"00333300"+"12333321"+"12333321"+"00333300"+"00022000"+"00011000"
    var rng = SeededRandom(seed:378)
    for i in 0..<22 {
        let at = Vec2(rng.range(120,630),rng.range(16,162))
        if at.distance(to:Vec2(432,112)) < 78 { continue }
        let tip:VectorBrush.Tip = i%4 == 0 ? .stamp : .star
        let id = try sweep("星灯 \(i)",tip,[at],rng.range(4,13),i%2 == 0 ? gold : "#B5EEE4",
                           [],Double(i*7),nil,alpha:rng.range(0.58,0.99),mask:tip == .stamp ? stamps : nil)
        wave(id,0,-1,Double(i%3)*18+10)
    }
    let clouds:[(Double,Double,Double,Double)] = [(170,251,126,62),(295,379,144,36),(476,550,158,32),(518,655,149,62),(47,142,99,37)]
    for (i,c) in clouds.enumerated() {
        let (x0,x1,y,w) = c
        let id = try sweep("云绢 \(i)",.chisel,[Vec2(x0,y),Vec2(x1,y)],w,"#B6D5D1",[0.8,0.28],39,nil,alpha:0.37)
        wave(id,Double(i+5),0)
    }
    flat("远山",Shapes.polygon([Vec2(-2,207),Vec2(35,143),Vec2(75,166),Vec2(145,121),Vec2(226,191),
         Vec2(247,175),Vec2(313,211),Vec2(354,186),Vec2(406,206),Vec2(510,169),Vec2(532,184),Vec2(607,117),
         Vec2(645,144),Vec2(645,238),Vec2(-2,238)]),"#2E5E80","#437F95")
    flat("前山",Shapes.polygon([Vec2(-2,142),Vec2(76,187),Vec2(109,169),Vec2(236,225),Vec2(281,216),
         Vec2(338,232),Vec2(424,217),Vec2(489,219),Vec2(536,195),Vec2(564,201),Vec2(645,160),Vec2(645,245),
         Vec2(-2,245)]),"#163052","#17435D")
    flat("海面",Shapes.rect(Rect(minX:-4,minY:236,maxX:644,maxY:405)),"#3B8E9F","#0F304D")
    for i in 0..<30 {
        let x = rng.range(-6,636), y = rng.range(238,384)
        let tint = i%2 == 0 ? "#8BD5CC" : "#183853"
        let id = try sweep("潮纹 \(i)",.chisel,[Vec2(x,y),Vec2(x+rng.range(20,135),y)],rng.range(4,12),tint,
                           [0.85,0.18],39,nil,alpha:rng.range(0.31,0.51))
        wave(id,rng.range(-11,11),1)
    }
    for i in 0..<14 {
        let y = 242 + 9.9*Double(i), x = 419 + rng.range(-27,27)
        let w = rng.range(8,34) + Double(i)*1.42
        let tip:VectorBrush.Tip = i%4 == 0 ? .bristle : .chisel
        let id = try sweep("碎金 \(i)",tip,[Vec2(x-w,y),Vec2(x+w,y)],rng.range(7,19),gold,
                           [0.82,0.28],tip == .chisel ? 39 : 0,nil,alpha:1-Double(i)*0.052)
        wave(id,rng.range(-15,15),1)
    }
    _ = try sweep("暗礁",.blob,[Vec2(-48,313),Vec2(83,336),Vec2(190,326),Vec2(280,321),Vec2(339,300)],74,night,[1,0.79,0.57,0.36,0.01])
    _ = try sweep("苔痕",.bristle,[Vec2(93,323),Vec2(184,315),Vec2(274,313),Vec2(326,304)],6,"#4C8F94",[0.38,1,0.73,0.23])
    _ = try sweep("星尘",.chalk,[Vec2(277,312),Vec2(327,303)],9,edge,[0.7,0.28])
    // The curved, heavy tail arcs below the leaf-covered branch.
    let tail = try sweep("猫尾",.blob,[Vec2(195,293),Vec2(180,312),Vec2(164,342),Vec2(165,368),
                             Vec2(180,382),Vec2(206,380),Vec2(215,369)],22,cat,[1,0.85,0.78,0.75,0.6,0.55,0.39])
    if let i = p.layerIndex(tail) { p.layers[i].pivot = Vec2(195,293) }
    wave(tail,0,0,-8)
    _ = try sweep("望月",.blob,[Vec2(196,291),Vec2(208,265),Vec2(215,245)],75,cat,[1,0.7,0.57])
    _ = try sweep("头",.blob,[Vec2(216,226)],61,cat)
    flat("左耳",Shapes.polygon([Vec2(186,224),Vec2(184,182),Vec2(211,204)]),cat)
    flat("右耳",Shapes.polygon([Vec2(221,201),Vec2(247,181),Vec2(245,221)]),cat)
    _ = try sweep("耳缘",.blob,[Vec2(246,184),Vec2(245,212)],3,gold,[0.28,0.97])
    _ = try sweep("胡须",.blob,[Vec2(238,226),Vec2(270,216)],2,cat,[0.96,0.03])
    _ = try sweep("胡须",.blob,[Vec2(236,229),Vec2(267,229)],2,cat,[0.92,0.03])
    _ = try sweep("轮廓光",.blob,[Vec2(241,239),Vec2(234,248),Vec2(229,252),Vec2(235,274)],3,gold,[0.2,0.85,1,0.3])
    _ = try sweep("项圈",.blob,[Vec2(187,247),Vec2(207,254),Vec2(227,253),Vec2(235,248)],6,"#E96752",[0.23,0.95,1,0.45])
    _ = try sweep("铃",.blob,[Vec2(234,256)],9,gold)
    _ = try sweep("古木",.blob,[Vec2(-15,385),Vec2(11,275),Vec2(44,185),Vec2(38,79),Vec2(7,-4)],88,night,[1,0.83,0.58,0.5,0.8])
    _ = try sweep("枝",.blob,[Vec2(37,122),Vec2(68,82),Vec2(142,45),Vec2(217,28),Vec2(247,4)],27,night,[0.98,0.69,0.45,0.19,0.01])
    for i in 0..<25 {
        let x = rng.range(36,228)
        let y = x < 144 ? 112-x*0.46 : 78-x*0.26
        let flip = i%2 == 0 ? -1.0 : 1.0
        let id = try sweep("夜叶 \(i)",.leaf,[Vec2(x,y+flip*rng.range(3,28))],rng.range(25,55),
                           i%4 == 0 ? "#174358" : night,[],flip*rng.range(38,87))
        wave(id,0,0,rng.range(-6,6))
    }
    let reeds:[(Double,Double,Double)] = [(589,382,318),(607,375,296),(620,390,315),(570,403,335)]
    for (i,stem) in reeds.enumerated() {
        let (x,y,top) = stem
        let straw = try sweep("芦穗 \(i)",.blob,[Vec2(x+14,414),Vec2(x+6,y),Vec2(x,top)],4,night,[0.98,0.8,0.25])
        _ = try sweep("",.leaf,[Vec2(x-2,top-5)],27,night,[],75,straw)
        _ = try sweep("",.leaf,[Vec2(x-11,top+28)],38,night,[],37,straw)
        _ = try sweep("",.leaf,[Vec2(x+14,top+41)],34,night,[],-42,straw)
        if let j = p.layerIndex(straw) { p.layers[j].pivot = Vec2(x+14,414) }
        wave(straw,0,0,rng.range(-3,3))
    }
    return p
}
let board = try crescent()
check(board.layers.count > 85 && board.layers.allSatisfy { $0.kind == .vector && $0.assetID == nil })
check(board.layers.filter { !$0.anim.rotation.isEmpty || !$0.anim.x.isEmpty }.count > 55)
try save("Moon-Watch",board)
print("PASS Moon-Watch: \(board.layers.count) editable layers, \(checks) total checks")
