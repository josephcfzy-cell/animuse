import Foundation

/// The linked source, the two-place choreography, and the final art direction
/// are three distinct project files. All poses are native vector animation.
enum Orrery {
    static let center = Vec2(240,135)
    static func project(_ name:String) -> Project {
        var p = Project(name:name)
        p.fps = 24; p.canvasWidth = 480; p.canvasHeight = 270; p.duration = 2
        p.backgroundHex = "#0C102B"; p.transparentBackground = false
        return p
    }
    static func drawing(_ name:String,_ shapes:[VectorShape],_ order:Int) -> Layer {
        let art = VectorArt(shapes:shapes)
        return Layer(name:name,kind:.vector,order:order,art:art,pivot:center,bounds:art.bounds)
    }
    static func dot(_ p:Vec2,_ r:Double,_ color:String,_ alpha:Double = 1) -> VectorShape {
        VectorShape(fillHex:color,commands:Shapes.circle(center:p,r:r),opacity:alpha)
    }
    static func stroke(_ path:[PathCommand],_ color:String,_ width:Double,_ opacity:Double = 1) -> VectorShape {
        VectorShape(fillHex:"#00000000",strokeHex:color,strokeWidth:width,commands:path,opacity:opacity)
    }
    static func orbiter() throws -> Project {
        var p = project("01 · 星蝶")
        var wings = [VectorShape]()
        for sign in [-1.0,1.0] {
            func v(_ x:Double,_ y:Double) -> Vec2 { center + Vec2(sign*x,y) }
            let shape:[PathCommand] = [
                .move(v(0,1)),.cubic(c1:v(7,-29),c2:v(35,-36),to:v(52,-31)),
                .cubic(c1:v(47,-11),c2:v(40,-2),to:v(32,2)),
                .cubic(c1:v(43,18),c2:v(19,27),to:v(24,38)),
                .cubic(c1:v(11,25),c2:v(9,9),to:v(0,3)),.close
            ]
            let g = Gradient(stops:[.init(offset:0,hex:"#394597"),.init(offset:0.55,hex:"#5FBCBC"),.init(offset:1,hex:"#E3FFC5")],
                             start:Vec2(sign > 0 ? 0:1,0.65),end:Vec2(sign > 0 ? 1:0,0.2))
            wings.append(VectorShape(fillHex:"#5FBCBC",strokeHex:"#FFDF9D",strokeWidth:0.85,commands:shape,gradient:g))
            for i in 0..<7 {
                let f = Double(i)/6
                let tip = v(25+22*(1-f),-29+48*f)
                let arc:[PathCommand] = [.move(v(3,0)),.quad(control:v(17,-11+20*f),to:tip)]
                wings.append(stroke(arc,"#171F58",0.9,0.8))
                wings.append(dot(tip,0.86,"#FFEDB8"))
            }
            wings.append(dot(v(32,-17),7,"#35417C"))
            wings.append(dot(v(32,-17),5,"#95E7CF"))
            wings.append(dot(v(32,-17),3,"#141B4A"))
            wings.append(dot(v(31,-18),1.2,"#FFFFFF"))
            wings.append(stroke([.move(v(0,-4)),.quad(control:v(5,-23),to:v(14,-23))],"#FFE7B0",0.8))
            wings.append(dot(v(14,-23),1.2,"#FFEAC0"))
        }
        let flying = drawing("鎏金翅",wings,1)
        let gem = drawing("宝石",[
            stroke([.move(center-Vec2(0,12)),.line(center+Vec2(0,19))],"#FFE8A8",3),
            dot(center,9.5,"#FFE8A8"),dot(center,8,"#191B45"),dot(center,6,"#F8467A")],2)
        p.layers = [flying,gem]
        var flutter = LayerAnimation()
        flutter.scaleX.setKey(time:0,value:1,easing:.easeInOut)
        flutter.scaleX.setKey(time:0.25,value:0.48,easing:.easeInOut)
        flutter.scaleX.setKey(time:0.5,value:1,easing:.easeInOut)
        let clip = ActionClip(name:"振翅",duration:0.5,bones:[:],layers:[flying.id:flutter])
        try p.storeAction(clip)
        try p.linkAction(clipID:clip.id,name:"振翅 · 循环",start:0,duration:2,repeats:4)
        return p
    }
    static func starfield() -> Project {
        var p = project("03 · 星蝶巡游")
        let g = Gradient(stops:[.init(offset:0,hex:"#40558B"),.init(offset:0.55,hex:"#14294A"),.init(offset:1,hex:"#060F27")],
                         start:Vec2(0.5,0.5),end:Vec2(0.5,0.5),radial:true,radius:0.68)
        let backdrop = VectorShape(fillHex:"#061934",commands:Shapes.rect(Rect(center:center,size:Vec2(480,270))),gradient:g)
        var rings = [backdrop]
        var rng = SeededRandom(seed:27183)
        for _ in 0..<180 {
            let pt = Vec2(rng.range(0,480),rng.range(0,270))
            rings.append(dot(pt,rng.range(0.2,1.4),"#FFE3A2",rng.range(0.1,0.68)))
        }
        for i in 0..<6 {
            let rx = 107+11*Double(i), ry = 58+6*Double(i)
            let path = (0...96).map { j -> Vec2 in
                let theta = Double(j)*Double.pi/48
                return center + Vec2(cos(theta)*rx,sin(theta)*ry)
            }
            rings.append(stroke(PathBuilder.polygonPath(path,closed:true),"#FFDF97",i == 2 ? 1.25 : 0.55,i == 2 ? 0.8:0.37))
        }
        for i in 0..<72 {
            let a = Double(i)*Double.pi/36
            let v = Vec2(cos(a),sin(a))
            let pos = center + Vec2(v.x*175,v.y*102)
            rings.append(stroke([.move(pos),.line(pos+v*(i%6 == 0 ? 6:2))],"#FEE6B9",0.65,0.74))
        }
        for i in (1...24).reversed() { rings.append(dot(center,35+Double(i)*1.22,"#FFE699",0.025)) }
        rings.append(dot(center,35,"#FFF4CC"))
        rings.append(dot(center+Vec2(9,-6),30,"#243C68"))
        rings.append(stroke(Shapes.circle(center:center,r:40),"#FFE8A2",0.72))
        for i in 0..<8 {
            let v = Vec2(1,0).rotated(by:Double(i)*Double.pi/4)
            rings.append(dot(center+v*44,1.4,"#FFF0BE"))
        }
        p.layers = [drawing("星盘",rings,-100)]
        return p
    }
    static func save(_ p:Project, as name:String, to dir:URL) throws {
        let package = dir.appendingPathComponent(name + ".animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:package)
        let decoded = try ProjectPack.load(Data(contentsOf:package)).0
        precondition(decoded == p)
        let html = HTMExport.encode(project:decoded,audio:nil,options:.init(fps:p.fps))
        try html.write(to:dir.appendingPathComponent(name + ".html"),atomically:true,encoding:.utf8)
        let svg = try StandaloneSVG.encode(decoded,time:0.5)
        try svg.write(to:dir.appendingPathComponent(name + ".svg"))
    }
}
