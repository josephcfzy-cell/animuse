import Foundation

/// An original set of depth-separated vector plates. No imported bitmaps,
/// baked video or online assets. Camera and prop keys remain editable.
enum Daybreak {
    static func save(_ folder: URL) throws {
        var p = Project(name: "拂晓 · Daybreak")
        p.canvasWidth = 640; p.canvasHeight = 360; p.duration = 2; p.fps = 24
        p.transparentBackground = false; p.backgroundHex = "#E5A383"
        typealias V = VectorShape
        func polygon(_ color: String, _ values: [Double]) -> V {
            let pts = stride(from:0, to:values.count, by:2).map { Vec2(values[$0], values[$0+1]) }
            return V(fillHex:color,commands:Shapes.polygon(pts))
        }
        func glow(_ c: String, _ x: Double, _ y: Double, _ rx: Double, _ ry: Double) -> V {
            V(fillHex:c, commands:Shapes.ellipse(center:Vec2(x,y),rx:rx,ry:ry))
        }
        func line(_ c: String, _ x: Double, _ y: Double, _ tx: Double, _ ty: Double, _ width: Double) -> V {
            V(fillHex:c, commands:Shapes.capsule(from:Vec2(x,y),to:Vec2(tx,ty),width:width))
        }
        func gradient(_ a: String, _ b: String, _ y: Double, _ height: Double) -> V {
            V(fillHex:a,commands:Shapes.rect(Rect(minX:-80,minY:y,maxX:720,maxY:y+height)),
              gradient:Gradient(stops:[GradientStop(offset:0,hex:a),GradientStop(offset:1,hex:b)],
                                start:Vec2(0,0), end:Vec2(0,1)))
        }
        func plate(_ name: String, _ z: Double, _ shapes: [V], _ dx: Double = 0, _ dy: Double = 0) {
            let art = VectorArt(shapes:shapes)
            var layer = Layer(name:name,kind:.vector,order:p.layers.count,art:art,bounds:art.bounds)
            layer.planeDistance = z
            if dx != 0 {
                layer.anim.x.setKey(time:0,value:0,easing:.linear)
                layer.anim.x.setKey(time:2,value:dx,easing:.linear)
            }
            if dy != 0 {
                layer.anim.y.setKey(time:0,value:0,easing:.easeInOut)
                layer.anim.y.setKey(time:1.3,value:dy,easing:.easeInOut)
                layer.anim.y.setKey(time:2,value:dy*0.7)
            }
            p.layers.append(layer)
        }
        plate("天空 / 60m",60,[gradient("#545586","#FFB991",-15,176),gradient("#FFB991","#FFDD9F",161,80)])
        var stars = [V]()
        for i in 0..<64 {
            let x = Double((i*113+35) % 657), y = Double((i*47+3) % 103)
            let radius = 0.4 + Double(i%4)/5
            stars.append(glow("#FFEFC4A0",x,y,radius,radius))
        }
        plate("残星",54,stars)
        plate("晨光",45,[glow("#FFD28D1B",456,127,108,108),glow("#FFE5AC29",456,127,89,89),
            glow("#FFEBBC44",456,127,68,68),glow("#FFF2C4",456,127,56,56)])
        var haze = [V]()
        for (x,y,len) in [(395.0,109.0,92.0),(503,133,122),(353,150,93),(65,96,87),(51,107,101),(483,66,75)] {
            haze.append(line("#FFF0D1A8",x,y,x+len,y,1.5))
            haze.append(line("#FFF0D18C",x+11,y+4,x+len*0.5,y+4,1))
        }
        plate("云丝",38,haze,-21,0)
        plate("群山·远",31,[
            polygon("#C88480",[-80,174,24,150,58,158,111,121,129,133,171,103,216,154,257,143,337,180,386,158,407,168,456,149,536,173,580,130,710,163,710,237,-80,237]),
            polygon("#FFC59B", [154,116,171,103,202,138,177,119,177,129,166,114]),
            polygon("#EAA388", [89,136,111,121,124,132,109,127]),
            polygon("#CF8F82",[389,172,456,149,475,157,453,155,406,176])
        ],-3)
        plate("湖面",28,[gradient("#FFCF93","#53648B",214,176)])
        var water = [V]()
        for i in 0..<26 {
            let d = Double(i)
            let x = 453 + sin(d*13.0) * (4 + d*1.2)
            let y = 218 + d*3.6
            let width = 6.0 + (1 + cos(d*4.5))*12.0 + d*0.9
            water.append(line(i < 12 ? "#FFF1BC" : "#FFCB9DA8",x-width,y,x+width,y,1.4))
        }
        for i in 0..<36 {
            let x = Double((i*77+13)%640), y = 221+Double((i*29+5)%118)
            water.append(line("#FFE6B267",x,y,x+Double(5+i%24),y,0.8))
        }
        plate("碎金",24,water,-7)
        plate("群山·中",21,[
            polygon("#865A74",[-62,121,27,139,60,166,96,163,136,149,176,171,265,184,279,174,366,210,405,217,-62,217]),
            polygon("#965F74",[740,74,643,111,625,135,601,126,561,157,544,151,485,198,447,215,740,215]),
            polygon("#AF6871",[601,126,585,158,559,168,556,176,517,190,553,155,567,158])
        ],-11)
        plate("松林山脊",15,[
            polygon("#464368",[-80,133,42,178,87,171,169,207,244,208,300,229,-80,229]),
            polygon("#534364",[730,105,650,136,561,207,482,225,730,225]),
            polygon("#403955",[736,199,588,223,523,251,736,251])
        ],-16)
        func pine(_ x: Double, _ y: Double, _ h: Double, _ color: String) -> [V] {
            var parts = [polygon(color,[x-h*0.021,y,x,y-h,x+h*0.021,y])]
            for i in 0..<6 {
                let k = Double(i), w = h*(0.048+0.018*k)
                let yy = y-h*(1.0-0.114*k)
                parts.append(polygon(color,[x,yy,x+w,yy+h*0.25,x+w*0.27,yy+h*0.225,x,yy+h*0.26,x-w,yy+h*0.24]))
            }
            return parts
        }
        var distant = [V]()
        for i in 0..<28 {
            let x = Double(i)*10
            let height = 8 + 9 * (sin(Double(i)*23)+1)
            distant += pine(x,177+x*0.19+4*cos(x/8),height,"#464368")
        }
        plate("林线",14,distant,-16)
        var gulls = [V]()
        for (x,y,d) in [(330.0,125.0,10.0),(368,143,6),(381,124,4),(347,156,5)] {
            gulls.append(V(fillHex:"#56364B",commands:[.move(Vec2(x-d,y-3)),
                .quad(control:Vec2(x-3,y-5),to:Vec2(x,y)),
                .quad(control:Vec2(x+2,y-6),to:Vec2(x+d,y-4)),
                .quad(control:Vec2(x+4,y-4),to:Vec2(x,y+3)),
                .quad(control:Vec2(x-5,y-3),to:Vec2(x-d,y-3)),.close]))
        }
        plate("雁群",12,gulls,43,-9)
        var balloon = [V]()
        // Two anchored suspension lines and a wicker basket below the silk envelope.
        balloon.append(line("#392F43",177,155,183,199,1.9))
        balloon.append(line("#392F43",208,155,202,199,1.9))
        balloon.append(polygon("#4B303F",[181,192,204,192,202,207,184,207]))
        balloon.append(polygon("#9A5141",[183,195,201,195,200,204,185,204]))
        for x in [186.0,191,196] { balloon.append(line("#D08455",x,196,x+1,203,1.0)) }
        balloon.append(line("#342939",181,193,204,193,3.2))
        balloon.append(glow("#382639",190,188,3.1,3.8))
        balloon.append(glow("#382639",197,189,2.4,3.0))
        func strip(_ color: String, _ radius: Double) -> V {
            let x = 192.0
            return V(fillHex:color,commands:[.move(Vec2(x,46)),
              .cubic(c1:Vec2(x+radius*0.72,46),c2:Vec2(x+radius,78),to:Vec2(x+radius,99)),
              .cubic(c1:Vec2(x+radius,133),c2:Vec2(x+radius*0.38,157),to:Vec2(x+radius*0.18,173)),
              .line(Vec2(x-radius*0.18,173)),
              .cubic(c1:Vec2(x-radius*0.38,157),c2:Vec2(x-radius,133),to:Vec2(x-radius,99)),
              .cubic(c1:Vec2(x-radius,78),c2:Vec2(x-radius*0.72,46),to:Vec2(x,46)),.close])
        }
        for (color,radius) in [("#7F2849",56.0),("#FF9961",51),("#D13D43",39),("#FFE1A6",24),("#F1543F",10)] {
            balloon.append(strip(color,radius))
        }
        balloon.append(V(fillHex:"#70233654",commands:[.move(Vec2(136,99)),
            .quad(control:Vec2(183,148),to:Vec2(248,99)),
            .cubic(c1:Vec2(248,133),c2:Vec2(212,157),to:Vec2(202,173)),
            .line(Vec2(182,173)),.cubic(c1:Vec2(169,154),c2:Vec2(136,133),to:Vec2(136,99)),.close]))
        balloon.append(line("#542E43",182,173,202,173,5))
        balloon.append(line("#542E43",184,46,200,46,3))
        for k in 0...7 {
            let t = Double(k)/7 * Double.pi
            balloon.append(glow("#FFF1BC",192+cos(t)*53,99+sin(t)*13,1.4,1.4))
        }
        plate("热气球 · 零视差",10,balloon,55,-20)
        plate("近岸",6,[polygon("#303047",[-80,201,26,223,76,255,236,289,305,314,448,345,732,253,732,430,-80,430])],-33)
        var front = [V]()
        for i in 0..<27 {
            let x = Double(i)*31
            let h = 48 + 23 * sin(Double(i)*27) + 140*pow(abs(x-366)/412,2)
            front += pine(x,360 + 10*cos(x/30),h,"#202438")
        }
        front.append(polygon("#202438",[-90,290,316,348,437,326,796,254,800,410,-90,410]))
        plate("近景松林",4.8,front,-68)
        var trunks = [V]()
        for (x,y,h) in [(34.0,394.0,312.0),(81,388,217),(684,402,286),(770,411,346)] {
            trunks += pine(x,y,h,"#121B2C")
        }
        plate("松影",3.9,trunks,-106)
        try StereoEdit.set(baselineMM:112, convergenceM:10, layout:.sideBySide, swapEyes:false).apply(to:&p)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(p).write(to:folder.appendingPathComponent("Daybreak.animuse"))
        let pack = folder.appendingPathComponent("Daybreak.animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:pack)
        let reloaded = try ProjectPack.load(Data(contentsOf:pack)).0
        precondition(p == reloaded)
    }
}
