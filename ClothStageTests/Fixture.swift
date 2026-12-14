
func solid(_ hex:String,_ q:[Vec2],_ opacity:Double=1) -> VectorShape {
    VectorShape(fillHex:hex,commands:Shapes.polygon(q),opacity:opacity)
}
func plate(_ hex:String,_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ opacity:Double=1) -> VectorShape {
    VectorShape(fillHex:hex,commands:Shapes.rect(Rect(minX:x,minY:y,maxX:x+w,maxY:y+h)),opacity:opacity)
}
func disc(_ hex:String,_ x:Double,_ y:Double,_ r:Double,_ opacity:Double=1) -> VectorShape {
    VectorShape(fillHex:hex,commands:Shapes.circle(center:Vec2(x,y),r:r),opacity:opacity)
}
func layer(_ title:String,_ shapes:[VectorShape]) -> Layer {
    let art = VectorArt(shapes:shapes)
    return Layer(name:title,kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
}
func stage(_ layers:[Layer]) -> Project {
    var p = Project(name:"绯幕 · 月出")
    p.canvasWidth = 640; p.canvasHeight = 360; p.duration = 4; p.fps = 24
    p.layers = layers
    for i in p.layers.indices { p.layers[i].order = i }
    return p
}

/// Original title-card artwork. All of it is made of native project shapes.
/// The bottom silk border and central crest really cross the selected seam.
func twilight() -> (Project,ClothStage.Settings) {
    var sky = plate("#111633",0,0,640,360)
    sky.gradient = Gradient(stops:[.init(offset:0,hex:"#081127"),.init(offset:0.4,hex:"#2B4764"),
        .init(offset:0.66,hex:"#C67571"),.init(offset:0.8,hex:"#ECAC7B"),.init(offset:1,hex:"#423D60")],
        start:Vec2(0.5,0),end:Vec2(0.5,1))
    var evening = [sky]
    for i in 0..<100 {
        let x = Double((i*211+15)%640), y = Double((i*i*23+i*7+17)%184)
        evening.append(disc("#FFF3CC",x,y,i%7 == 0 ? 1.1:0.6,0.25+Double(i%7)*0.09))
    }
    var moon = [VectorShape]()
    for r in [96,80,71,64,60] { moon.append(disc("#FFD385",320,148,Double(r),0.075)) }
    moon.append(disc("#FFE3AA",320,148,55))
    moon.append(disc("#FFF0CB",320,148,52))
    var terrain = [VectorShape]()
    let colors = ["#B26B70","#875666","#523956","#272D4E","#122439"]
    for j in 0..<5 {
        var outline = [Vec2(0,298)]
        for x in stride(from:0,through:640,by:5) {
            let k = Double(j), f = Double(x)
            let valley = 80*abs(f-320)/320
            let ridge = 226+16*k-valley + sin(f*0.044+k*1.34)*12 + cos(f*0.12-k)*3
            outline.append(Vec2(f,ridge+sin(f*1.3)*1.1))
        }
        outline.append(Vec2(640,298))
        terrain.append(solid(colors[j],outline))
    }
    var lake = plate("#344967",0,285,640,75)
    lake.gradient = Gradient(fromHex:"#584663",toHex:"#131D34")
    var water = [lake]
    for i in 0..<55 {
        let d = Double(i), x = 321+sin(d*6.9)*26, y = 285+d*1.37
        let w = (58-d*0.47)*(0.48+0.4*cos(d*2.3))
        water.append(plate("#EDB07B",x-w,y,2*w,0.9,0.35))
    }
    var tower = [VectorShape]()
    tower.append(solid("#141A30",[Vec2(196,302),Vec2(246,291),Vec2(288,279),Vec2(316,278),Vec2(368,284),Vec2(398,297),Vec2(444,305)]))
    tower.append(plate("#101629",316,195,2,42))
    tower.append(disc("#FFDF90",317,214,2))
    for j in 0..<4 {
        let span = 13+Double(j)*4, y = 223+Double(j)*15
        tower.append(plate("#151C30",317-span*0.56,y,1.12*span,15))
        for i in -1...1 { tower.append(plate("#FFD07C",316+Double(i)*4,y+5,2,5)) }
        tower.append(solid("#13192C",[Vec2(317,y-8),Vec2(317+span*0.8,y),Vec2(317+span,y-2),
                                      Vec2(317+span*0.85,y+3),Vec2(317-span*0.85,y+3),Vec2(317-span,y-2),Vec2(317-span*0.8,y)]))
    }
    for i in 0..<24 {
        let x = Double((i*253+13)%640), y = 244+Double(i%4)*6
        if x > 230 && x < 408 { continue }
        tower.append(disc("#FFBA70",x,y,4,0.09))
        tower.append(disc("#FFF0A4",x,y,0.8))
    }
    var rod = [plate("#130F23",0,25,640,8),plate("#BA7944",0,25,640,1)]
    for x in [184.0,456.0] {
        rod += [plate("#7F4740",x-3,28,6,19),disc("#34192B",x,31,9),disc("#E0B06A",x,31,6),disc("#F8D78E",x,31,3)]
    }
    var silk = [plate("#B83142",184,40,272,176)]
    for i in 0..<8 {
        let x = 184+Double(i)*34
        silk.append(solid(i%2 == 0 ? "#76142D":"#F77055",
                          [Vec2(x,40),Vec2(x+17,40),Vec2(x+34,216),Vec2(x,216)],0.34))
    }
    // Geometric brocade: every polygon is clipped in material space.
    for x in [189.0,447.0] { silk.append(plate("#F7BC70",x,40,4,176)) }
    for y in [48.0,205.0] { silk.append(plate("#F7BC70",184,y,272,3)) }
    for y in [53.0,202.0] { silk.append(plate("#F2A45C",184,y,272,1)) }
    func diamond(_ x:Double,_ y:Double,_ r:Double,_ color:String) -> VectorShape {
        solid(color,[Vec2(x,y-r),Vec2(x+r,y),Vec2(x,y+r),Vec2(x-r,y)])
    }
    for (r,c) in [(64.0,"#F7BC70"),(60.0,"#761C38"),(55.0,"#E28D58"),(53.0,"#961D3C")] {
        silk.append(diamond(320,128,r,c))
    }
    for i in [-1.0,1.0] {
        silk.append(diamond(320+88*i,128,12,"#F8CA7A"))
        silk.append(diamond(320+88*i,128,8,"#861D39"))
    }
    let disk = (0..<28).map { i -> Vec2 in
        let a = 2*Double.pi*Double(i)/28
        return Vec2(320+cos(a)*31,128+sin(a)*31)
    }
    silk.append(solid("#FFE2A0",disk))
    for i in 0..<3 {
        let w = 35+Double(i*5), y = 127+Double(i*5)
        silk.append(plate("#961D3C",320-w,y,2*w,2))
    }
    let scene = stage([layer("星夜",evening),layer("月",moon),layer("山色",terrain),layer("江",water),layer("浮屠",tower),layer("挂轴",rod),layer("绯幕",silk)])
    let controls = ClothStage.Settings(first:0,last:95,columns:6,rows:4,seam:3,pins:[0,6],
        wind:24,gravity:420,pull:38,stiffness:0.17,damping:1.65,floorY:294,trigger:.frame,threshold:17,depth:5)
    return (scene,controls)
}

/// Use Animuse's own mixer and synthesizer, not a placeholder or downloaded score.
func score(_ p:inout Project, in out:URL) throws -> URL {
    func cue(_ kind:AudioArrangement.Score.Kind,_ start:Int,_ end:Int,_ root:Int,_ gain:Double,_ pan:Double) -> AudioArrangement.Clip {
        let score = AudioArrangement.Score(kind:kind,bpm:84,root:root,frames:(end-start)*2000,duck:0)
        return score.makeClip(start:Double(start)/24,gain:gain,pan:pan)
    }
    let mix = AudioArrangement(clips:[cue(.strings,0,96,57,1.35,-0.1),
                                      cue(.felt,0,96,57,1.5,0.1),
                                      cue(.surf,15,42,65,0.72,0),
                                      cue(.pulse,17,32,69,1.2,0),
                                      cue(.felt,51,96,69,0.56,-0.16)])
    p.markers = [Marker(time:0,name:"绯幕"),Marker(time:17.0/24,name:"断线"),Marker(time:51.0/24,name:"月出")]
    p.audioArrangement = mix
    let audio = try AudioMixEngine.render(mix,duration:p.duration) { _,_,_ in throw AudioArrangement.Problem.missing }
    let url = out.appendingPathComponent("Moonrise.wav")
    try audio.write(to:url)
    try AudioMixEngine.publish(AudioTrack(fileName:url.lastPathComponent,displayName:"绯幕 · 月出",duration:audio.duration),mix:mix,to:&p)
    return url
}
