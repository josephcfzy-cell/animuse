import Foundation

/// Original, editable exposure chart built from Animuse paths, not a pre-rendered
/// picture. 48 frames; the train moves 23 px each frame while the distant
/// scenery and overhead wires stay still. Frame 24 is the comparison frame.
enum ShutterStudy {
    static func make() throws -> Project {
        var p = Project(name:"夜行线 · 快门研究")
        p.canvasWidth = 640; p.canvasHeight = 360; p.fps = 24; p.duration = 2
        p.transparentBackground = false
        p.backgroundHex = "#272451"
        let sky = Gradient(stops: [
            .init(offset:0,hex:"#131D43"), .init(offset:0.48,hex:"#634476"),
            .init(offset:0.81,hex:"#EA8079"), .init(offset:1,hex:"#FFBF88")
        ],start:Vec2(0.5,0),end:Vec2(0.5,1))
        typealias Shape = VectorShape
        func rect(_ col:String,_ x:Double,_ y:Double,_ w:Double,_ h:Double, _ radius:Double=0) -> Shape {
            let r = Rect(minX:x,minY:y,maxX:x+w,maxY:y+h)
            return Shape(fillHex:col,commands:radius>0 ? Shapes.roundedRect(r,radius:radius) : Shapes.rect(r))
        }
        func disc(_ col:String,_ x:Double,_ y:Double,_ radius:Double) -> Shape {
            Shape(fillHex:col,commands:Shapes.circle(center:Vec2(x,y),r:radius))
        }
        func poly(_ col:String,_ pairs:[Double]) -> Shape {
            Shape(fillHex:col,commands:Shapes.polygon(stride(from:0,to:pairs.count,by:2).map { Vec2(pairs[$0],pairs[$0+1]) }))
        }
        func layer(_ name:String,_ shapes:[Shape],dx:Double = 0) {
            let art = VectorArt(shapes:shapes)
            var item = Layer(name:name,kind:.vector,order:p.layers.count,art:art,pivot:art.bounds.center,bounds:art.bounds)
            if dx != 0 {
                item.anim.x.setKey(time:0,value:-dx,easing:.linear)
                item.anim.x.setKey(time:p.duration,value:dx,easing:.linear)
            }
            p.layers.append(item)
        }
        var skyShape = rect("#14122D",0,0,640,242)
        skyShape.gradient = sky
        var stars = [skyShape]
        for i in 0..<74 {
            let x = Double((i * 197 + 2 * i * i + 28) % 640)
            let y = Double((i * 43 + 23) % 107)
            let radius = 0.42 + Double(i % 7) / 10
            stars.append(disc(i % 4 == 0 ? "#FCECD0EB" : "#DAD8FC99",x,y,radius))
        }
        stars += [disc("#FDC8A413",147,116,101),disc("#FDC8A41A",147,116,79),
                  disc("#FFECC512",147,116,67),disc("#FFE3B9",147,116,59)]
        for i in 0..<5 {
            let x = Double(i * 131) - 26
            let y = Double(71 + (i * 37) % 67)
            stars.append(poly("#FFB48F66",[x,y,x+54,y-3,x+104,y-1,x+126,y-2,x+183,y+3,x+89,y+2,x+22,y+4]))
        }
        layer("日落与星群",stars)
        layer("远岭",[
            poly("#A45C77",[0,159,42,136,68,141,82,135,126,161,184,176,239,132,277,150,313,125,394,168,457,136,478,142,538,117,623,160,640,153,640,249,0,249]),
            poly("#734C71",[0,137,55,161,118,145,185,182,212,165,269,183,305,169,372,181,456,146,486,159,536,132,640,183,640,246,0,246]),
            poly("#523E67",[0,167,47,158,80,176,144,164,220,194,297,178,344,196,417,165,462,184,494,175,525,181,591,158,640,167,640,252,0,252])])
        var city = [Shape]()
        for i in 0..<42 {
            let x = Double(i * 16)
            let y = 164 + Double((i * 23 + i*i*3) % 42)
            let w = Double(12 + i%9)
            city.append(rect(i%2==0 ? "#39355B" : "#413760",x,y,w,248-y))
            for k in 0...2 where (k+i)%3 != 0 {
                city.append(rect("#FFAC77CA", x+3 + Double(k * 4), y+6, 2, 2))
            }
        }
        layer("城市灯火",city)
        var water = rect("#252143",0,230,640,130)
        water.gradient = Gradient(fromHex:"#79536F",toHex:"#161935",angleDeg:90)
        var ripples = [water]
        for i in 0..<90 {
            let y = Double((i*37) % 120) + 240
            let x = Double((i*i*23 + i*9) % 640)
            ripples.append(rect("#C793A138",x,y,Double(i%23 + 8),0.9))
        }
        for i in 0..<31 {
            let y = Double(i*3 + 246)
            let w = 62.0 - Double(i) * 1.2
            ripples.append(rect("#FFC18880",147 - w*0.5 + Double((i*i)%21) - 9,y,w,1.2))
        }
        layer("湖面倒影",ripples)
        var bridge = [rect("#1F1C39",0,224,640,15),rect("#655073",0,231,640,1),
                      rect("#14162F",0,237,640,4)]
        for i in 0..<6 {
            let x = Double(i*128)
            bridge.append(rect("#181832",x-8,226,16,122))
            bridge.append(poly("#25203F",[x-46,240,x+46,240,x+28,244,x+15,256,x+8,271,x-8,271,x-15,256,x-28,244]))
            bridge.append(rect("#473657",x-8,272,2,66))
            bridge.append(rect("#151830",x-14,324,28,8))
        }
        layer("高架桥",bridge)
        var rail = [Shape]()
        for i in 0..<3 {
            let x = 62.0 + Double(i) * 146
            rail += [rect("#F4D5BC",x,188,142,33,5),rect("#B7424C",x,209,142,10,2),
                     rect("#612E4B",x+5,218,132,5),rect("#352840",x+15,220,21,6),
                     rect("#352840",x+106,220,21,6),rect("#DF9674",x+22,185,62,4,2)]
            for j in 0..<7 {
                let a = x + 8.0 + Double(j) * 18.0
                rail.append(rect("#432C48",a,194,15,10,2))
                rail.append(rect((j+i)%4 == 0 ? "#BA7668" : "#FFB75F",a+1,195,13,8,1))
                if (j+i)%3==1 { rail.append(disc("#7A4954",a+7,201,2.6)) }
            }
            rail.append(rect("#E88668",x+132,192,6,24,1))
        }
        rail += [Shape(fillHex:"#F6D7BA",commands:[.move(Vec2(487,188)),.line(Vec2(512,188)),
                    .cubic(c1:Vec2(533,188),c2:Vec2(556,204),to:Vec2(571,213)),
                    .quad(control:Vec2(580,221),to:Vec2(561,221)),.line(Vec2(487,221)),.close]),
                 poly("#5A435E",[511,191,526,191,546,200,554,206,526,203]),
                 poly("#C34C4B",[487,209,553,212,570,215,567,219,487,219]),
                 disc("#FFFCCF",564,213,2.8),
                 poly("#FFE8B53D",[564,211,636,196,636,223,564,215]),
                 rect("#FFF6D9",90,209,401,1)]
        layer("疾驶的夜车",rail,dx:552)
        var wires = [Shape]()
        for i in 0..<5 {
            let x = Double(i*159 + 23)
            wires.append(rect("#1D1935",x,150,3,75))
            wires.append(poly("#181629",[x,155,x+34,155,x+34,156,x+2,158,x+2,172,x,172]))
            wires.append(Shape(fillHex:"#00000000",strokeHex:"#25203F",strokeWidth:1,commands:[
                .move(Vec2(x-159,156)),.quad(control:Vec2(x-70,182),to:Vec2(x,156))]))
            wires.append(rect("#FCC279",x,149,3,2))
        }
        layer("接触网",wires)
        var ground = [poly("#10142A",[0,276,72,318,129,330,192,324,231,335,293,349,351,336,407,339,489,314,552,311,612,279,640,275,640,360,0,360])]
        for i in 0..<85 {
            let x = Double((i*167+55)%640)
            let y = 348 - abs(320-x)*0.13 + Double(i%15)
            let h = 18 + Double((i*13)%37)
            let k = Double((i*17)%23)-10
            ground.append(poly("#10142A",[x-4,y+8,x+k,y-h,x+3,y,x+16,y-h*0.64,x+5,y+10]))
        }
        layer("岸边芦苇",ground)
        try FilmExposure(angle:270,samples:12,grain:0.18,seed:1708,phase:0).apply(to:&p)
        return p
    }
}
