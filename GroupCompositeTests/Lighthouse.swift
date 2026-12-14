import Foundation

/// A real editable project rather than a video texture: passing a light sweep
/// from behind a folder mask onto the water, through two independently keyed
/// premultiplied groups. Geometry, timing and paint can all be revised.
enum Beacon {
    static func project() throws -> Project {
        var p=Project(name:"归灯 · 隔离合成")
        p.canvasWidth=640;p.canvasHeight=360;p.duration=4;p.fps=24
        p.backgroundHex="#08182C"
        p.backgroundGradient=Gradient(stops:[
            .init(offset:0,hex:"#08132B"), .init(offset:0.52,hex:"#284D6C"),
            .init(offset:0.7,hex:"#AE655A"), .init(offset:1,hex:"#DE8760")
        ],start:Vec2(0,0),end:Vec2(0,1))
        var seed=SeededRandom(seed:18446)
        func shape(_ c:String,_ path:[PathCommand],_ opacity:Double=1,_ grad:Gradient?=nil)->VectorShape {
            VectorShape(fillHex:c,commands:path,opacity:opacity,gradient:grad)
        }
        func poly(_ c:String,_ pairs:[(Double,Double)],_ opacity:Double=1)->VectorShape {
            shape(c,Shapes.polygon(pairs.map{Vec2($0.0,$0.1)}),opacity)
        }
        func disc(_ x:Double,_ y:Double,_ r:Double,_ color:String,_ alpha:Double=1)->VectorShape {
            shape(color,Shapes.circle(center:Vec2(x,y),r:r),alpha)
        }
        func box(_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ color:String,_ alpha:Double=1)->VectorShape {
            shape(color,Shapes.rect(Rect(minX:x,minY:y,maxX:x+w,maxY:y+h)),alpha)
        }
        @discardableResult
        func add(_ name:String,_ list:[VectorShape],_ visible:Bool=true)->UUID {
            let art=VectorArt(shapes:list)
            let item=Layer(name:name,kind:.vector,order:p.layers.count+1,visible:visible,art:art,pivot:art.bounds.center,bounds:art.bounds)
            p.layers.append(item); return item.id
        }
        func slide(_ id:UUID,_ amplitude:Double,_ phase:Double=0) {
            guard let i=p.layerIndex(id) else{return}
            for f in 0...4 {
                let dx=amplitude*sin(0.5*Double.pi*Double(f)+phase)
                p.layers[i].anim.x.setKey(time:Double(f),value:dx,easing:.easeInOut)
            }
        }
        var stars=[VectorShape]()
        for _ in 0..<126 {
            stars.append(disc(seed.range(0,640),seed.range(3,177),seed.range(0.25,1.25),"#EDDEBD",seed.range(0.3,0.95)))
        }
        _=add("星穹",stars)
        var ring=[VectorShape]()
        for j in (1...6).reversed() {ring.append(disc(428,118,58+Double(j*j),"#FFBD78",0.035))}
        ring.append(shape("#FFFFAF",Shapes.circle(center:Vec2(428,118),r:58),1,
                          Gradient(fromHex:"#FFF3C4",toHex:"#FFAC62",angleDeg:90)))
        let moon=add("月蚀",ring)
        slide(moon,3)
        var fog=[VectorShape]()
        for j in 0...6 {
            let x=seed.range(300,440), w=seed.range(64,152), h=seed.range(1,5)
            fog.append(shape("#9B6970",Shapes.roundedRect(Rect(center:Vec2(x,135+Double(j)*6),size:Vec2(w,h)),radius:h/2),0.46))
        }
        let haze=add("月前流云",fog); slide(haze,35,1)
        let ridge=poly("#243C57",[(0,179),(63,194),(102,186),(135,188),(226,168),(251,170),(278,186),(313,189),(356,201),(397,184),(409,187),(429,179),(513,171),(574,143),(594,147),(640,125),(640,237),(0,237)])
        add("远岸",[ridge])
        var town=[poly("#182C44",[(0,169),(41,173),(126,206),(207,201),(250,211),(342,215),(385,220),(419,214),(494,200),(553,187),(640,183),(640,232),(0,232)])]
        for _ in 0..<54 {
            town.append(box(seed.range(60,632),seed.range(219,229),seed.range(0.6,2.6),1.4,"#FFE4A7",seed.range(0.32,0.95)))
        }
        add("灯窗",town)
        let water=shape("#12304C",Shapes.rect(Rect(minX:0,minY:231,maxX:640,maxY:360)),1,Gradient(fromHex:"#256579",toHex:"#0B1E39"))
        add("潮面",[water])
        var ripple=[VectorShape](), shimmers=[VectorShape]()
        for _ in 0..<300 {
            let y=seed.range(232,355)
            ripple.append(box(seed.range(-20,640),y,seed.range(6,48),seed.range(0.5,2.2),"#7AC0BC",seed.range(0.05,0.24)))
        }
        for _ in 0..<90 {
            let y=seed.range(231,341), spread=14+(y-231)*0.4
            shimmers.append(box(426+seed.range(-spread,spread)-10,y,seed.range(2,35),seed.range(0.5,2.5),"#FDC889",seed.range(0.1,0.84)))
        }
        let currents=add("水纹",ripple), reflection=add("碎金",shimmers)
        slide(currents,14);slide(reflection,8,2)
        let rock=poly("#0D192F",[(0,178),(77,186),(105,203),(140,205),(155,214),(190,215),(222,204),(247,222),(267,225),(274,235),(296,246),(282,248),(189,248),(115,257),(53,250),(0,283)])
        add("礁岛",[rock,poly("#384959",[(0,178),(78,186),(105,203),(140,205),(155,214),(138,208),(103,209),(78,193),(34,191)])])
        var stone=[poly("#F9D5A0",[(170,103),(189,103),(200,218),(158,218)]),
                   poly("#39516A",[(170,103),(180,103),(179,218),(158,218)]),
                   poly("#8F524C",[(167,134),(192,134),(194,154),(164,154)]),
                   poly("#5D3C4D",[(167,134),(180,134),(180,154),(164,154)]),
                   box(161,99,36,6,"#102035"),box(167,81,24,18,"#162033"),
                   box(170,84,18,13,"#FFD69A"),poly("#102035",[(159,83),(179,69),(199,83)]),
                   box(178,58,2,17,"#0B1F32"),box(158,96,43,2,"#142332")]
        for j in 0..<8 {stone.append(box(158+Double(j)*6,92,1,8,"#142332"))}
        for y in [119.0,165,184,201] { stone.append(box(182,y,4,8,"#23314B")) }
        add("塔身",stone)
        let opening=add("光场开口",[box(187,0,453,228,"#010101")],false)
        let obstruction=add("遮光叶片",[poly("#070707",[(567,0),(640,0),(640,184),(601,210)])],false)
        let fan=add("长束",[poly("#FFCE6C",[(183,86),(687,34),(682,204),(183,95)],0.75)])
        let beam=add("内束",[poly("#FFF0B4",[(183,86),(683,66),(683,174),(183,93)],0.86)])
        let narrow=add("灯芯",[poly("#FFE6BD",[(183,89),(687,102),(685,140),(183,93)],0.85)])
        let inner=try GroupCompositeEdit.create(name:"内透镜",members:[narrow,beam],in:&p)
        try GroupCompositeEdit.apply(target:inner,isolate:true,blend:.screen,opacity:0.85,at:0,in:&p)
        let lighthouse=try GroupCompositeEdit.create(name:"灯光",members:[fan,inner],in:&p)
        try MaskStackEdit.apply(.set(target:lighthouse,entries:[.init(source:opening),.init(source:obstruction,operation:.subtract)]),in:&p)
        for (t,y,opacity) in [(0.0,-17.0,0.31),(1.0,9.0,0.66),(2.0,15.0,0.42),(3.0,0.0,0.2),(4.0,-17.0,0.31)] {
            try GroupCompositeEdit.apply(target:lighthouse,isolate:true,blend:.screen,opacity:opacity,at:t,in:&p)
            if let idx=p.layerIndex(lighthouse) {
                p.layers[idx].pivot=Vec2(179,90)
                p.layers[idx].anim.rotation.setKey(time:t,value:y,easing:.easeInOut)
            }
        }
        var glow=[disc(179,90,6,"#FFF8DE")]
        for r in [10.0,14,21,27] {glow.append(disc(179,90,r,"#FFCB7D",0.11))}
        let halo=add("透镜光环",glow)
        if let i=p.layerIndex(halo) { p.layers[i].blendMode = .screen }
        var boat=[poly("#09172D",[(363,269),(446,269),(429,280),(381,280)]),box(409,208,2,63,"#0B2036"),
                  poly("#F9E6BA",[(407,215),(406,265),(374,263)]),
                  poly("#DA8E67",[(414,227),(414,265),(438,265)]),box(390,267,35,3,"#FABA72")]
        boat.append(poly("#DA724A",[(411,207),(424,212),(411,215)]))
        let sail=add("归帆",boat)
        if let idx=p.layerIndex(sail) {
            for t in 0...4 {
                p.layers[idx].anim.y.setKey(time:Double(t),value:t%2==0 ? 0 : 2,easing:.easeInOut)
                p.layers[idx].anim.rotation.setKey(time:Double(t),value:t%2==0 ? 1.4 : -1,easing:.easeInOut)
            }
        }
        slide(sail,19,2.2)
        add("暗岸",[poly("#09152B",[(0,259),(46,251),(94,268),(138,280),(153,301),(191,300),(242,332),(302,343),(358,360),(0,360)]),
                  poly("#081224",[(640,263),(603,265),(537,301),(493,312),(470,334),(424,341),(401,360),(640,360)])])
        return p
    }
}
