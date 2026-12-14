import Foundation

enum MarqueeFixture {
    static func source() -> Project {
        var p = Project(name:"双灯 · 画布调度")
        p.canvasWidth = 640; p.canvasHeight = 360; p.duration = 2; p.fps = 24
        p.transparentBackground = true
        func plate(_ name:String, _ center:Vec2, _ order:Int, _ shapes:[VectorShape]) -> Layer {
            let art = VectorArt(shapes:shapes)
            return Layer(name:name,kind:.vector,order:order,art:art,pivot:center,bounds:art.bounds)
        }
        func disk(_ center:Vec2,_ r:Double,_ color:String) -> VectorShape {
            VectorShape(fillHex:color,commands:Shapes.circle(center:center,r:r))
        }
        func lamp(_ name: String,_ x:Double,_ color:String,_ order:Int) -> Layer {
            var shapes = [VectorShape(fillHex:"#C0844D",commands:Shapes.rect(Rect(center:Vec2(x,120),size:Vec2(6,102))))]
            shapes.append(disk(Vec2(x,120),34,"#613927"))
            shapes.append(disk(Vec2(x,120),30,color))
            shapes.append(disk(Vec2(x-11,109),5,"#FFF5CF"))
            for y in [85.0,155.0] {
                shapes.append(VectorShape(fillHex:"#D3A35C",commands:Shapes.rect(Rect(center:Vec2(x,y),size:Vec2(31,9)))))
            }
            return plate(name,Vec2(x,120),order,shapes)
        }
        let amber = lamp("暖灯",120,"#FFB13E",2), blue = lamp("蓝灯",240,"#49A7F5",3)
        let moon = plate("月",Vec2(486,88),4,[disk(Vec2(486,88),42,"#EBE3B1")])
        let ridge = plate("远山",Vec2(500,300),1,[
            VectorShape(fillHex:"#52465E",commands:Shapes.polygon([Vec2(260,360),Vec2(425,222),Vec2(510,319),Vec2(640,191),Vec2(640,360)])),
            VectorShape(fillHex:"#2A384C",commands:Shapes.polygon([Vec2(320,360),Vec2(510,275),Vec2(640,340),Vec2(640,360)]))
        ])
        var hidden = lamp("未曝光",180,"#FF0000",5); hidden.visible = false
        p.layers = [amber,blue,moon,ridge,hidden]
        return p
    }
    static let command = "第1秒全含框选图层 75,50 到 285,185 主选 暖灯 位移 48,32 旋转 90 缩放 1.25"
    static let json = #"{"preset":"layer_transform_group","shape":"inside","target":"暖灯","x":75,"y":50,"from":285,"to":185,"start":1,"moveX":48,"moveY":32,"rotate":90,"scaleX":1.25}"#
    static func matches(_ p:Project) -> Bool {
        let view = Pose(project:p,time:1)
        for i in 0..<2 {
            let l = p.layers[i]
            guard let xf = view.layerTransform[l.id], xf.apply(l.pivot).distance(to:Vec2(168,i == 0 ? 152 : 302)) < 0.0001,
                  abs(xf.scaleX - 1.25) < 0.0001, abs(xf.rotation - Double.pi/2) < 0.0001 else { return false }
        }
        return true
    }

    static func save(_ p:Project, to folder:URL, as name:String) throws -> Project {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let file = folder.appendingPathComponent(name+".animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:file)
        let result = try ProjectPack.load(Data(contentsOf:file)).0
        try HTMExport.encode(project:result,audio:nil,options:.init(fps:24)).write(to:folder.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
        return result
    }
}
