import Foundation

enum ProjectiveFixture {
    static let corners = [Vec2(55,42),Vec2(415,18),Vec2(330,246),Vec2(127,189)]
    static let request = "第1秒点群 纸鸢 0 框选 20,20 到 440,220 透视 55,42 415,18 330,246 127,189"
    static let custom = "基准点群 纸鸢 0 框选 0,0 到 70,70 绕 32,16 缩放 1.5,1 旋转 90 斜切 0.25,0 偏移 4,8"
    static func source(keyed:Bool = true) throws -> Project {
        var p = Project(name:"折光")
        p.canvasWidth = 480; p.canvasHeight = 272; p.duration = 2; p.fps = 24
        var kite = VectorShape(fillHex:"#82E6CF",commands:[
            .move(Vec2(32,32)),.cubic(c1:Vec2(160,8),c2:Vec2(288,204),to:Vec2(416,208)),
            .quad(control:Vec2(224,56),to:Vec2(32,208)),.close
        ])
        kite.hiddenAnchors = [2]
        let witness = VectorShape(fillHex:"#D86898",commands:Shapes.circle(center:Vec2(460,248),r:11))
        let art = VectorArt(shapes:[kite,witness])
        var layer = Layer(name:"纸鸢",kind:.vector,art:art,pivot:Vec2(90,141),bounds:art.bounds)
        if keyed {
            try layer.keyVectorArt(art,at:0,easing:.linear)
            try layer.keyVectorArt(art,at:1,easing:.easeInOut)
            try layer.keyVectorArt(art.transformed(by:.translation(Vec2(0,-10))),at:1.75,easing:.linear)
            layer.pointAnimation?.keys[1].curveWindow = Vec2(0.1,0.9)
            layer.pointAnimation?.keys[1].hold = true
        }
        p.layers = [layer]; try ProjectFile.validate(p)
        return p
    }
    static func emit(_ p:Project,label:String,folder:URL) throws -> Project {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let path = folder.appendingPathComponent(label+".animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:path)
        let reopened = try ProjectPack.load(Data(contentsOf:path)).0
        guard p == reopened else { throw VectorPointError.topology }
        let html = HTMExport.encode(project:reopened,audio:nil,options:.init(fps:p.fps))
        try Data(html.utf8).write(to:folder.appendingPathComponent(label+".html"))
        for frame in [0,12,24,39,42,47] {
            let t = Double(frame)/24
            try StandaloneSVG.encode(reopened,time:t).write(to:folder.appendingPathComponent(label+"-\(frame).svg"))
            let path = reopened.layers[0].vectorArt(at:t)!.shapes[0].commands
            var points = [[Double]]()
            for command in path {
                switch command {
                case let .move(p),let .line(p): points.append([p.x,p.y])
                case let .cubic(a,b,c): points.append([a.x,a.y,b.x,b.y,c.x,c.y])
                case let .quad(a,b): points.append([a.x,a.y,b.x,b.y])
                case .close: break
                }
            }
            try JSONEncoder().encode(points).write(to:folder.appendingPathComponent(label+"-\(frame).json"))
        }
        return reopened
    }
}
