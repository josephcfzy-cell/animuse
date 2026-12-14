import Foundation

/// Original, editable cut-paper profile. Each phoneme has its own silhouette,
/// not just a color difference. Source and receiving orders intentionally differ.
enum ActionProfileFixture {
    static let remap = "重定向动作 呼喊 图层 原嘴 到 侧嘴 为 侧喊 保留位移，映射 张口=大喊、闭口=抿唇、圆口=圆唇"
    static let place = "第2秒引用动作 侧喊 为 第一声，持续1秒；第4秒复制动作 侧喊"
    static let revise = "动作源键 侧喊 图层 侧嘴 换图 0.5秒 设为画稿 圆唇"
    static let names = ["抿唇","圆唇","大喊"]
    static let paths = ["vector:闭口","vector:圆口","vector:张口"]
    static let keyTimes = [0.5,0.7,1.0]
    static let sourcePath = ["原嘴"]

    private static func shape(_ color:String,_ path:[PathCommand]) -> VectorShape {
        VectorShape(fillHex:color,commands:path)
    }
    private static func ellipse(_ color:String,_ x:Double,_ y:Double,_ rx:Double,_ ry:Double) -> VectorShape {
        shape(color,Shapes.ellipse(center:Vec2(x,y),rx:rx,ry:ry))
    }
    private static func polygon(_ color:String,_ pts:[Vec2]) -> VectorShape {
        shape(color,Shapes.polygon(pts))
    }
    private static func sheet(_ name:String, _ shapes:[VectorShape], _ order:Int, _ parent:UUID? = nil) -> Layer {
        let art = VectorArt(shapes:shapes)
        return Layer(name:name,kind:.vector,parentID:parent,order:order,art:art,bounds:art.bounds)
    }
    private static var plate: Layer {
        let night = "#132D43", sky = "#23566B", dark = "#101C32", rim = "#F9CC84"
        let ink = "#332335", blush = "#D97E64", skin = "#F8AC79"
        var v = [ellipse(sky,238,160,185,185),ellipse("#FFE2A2",275,146,124,124)]
        v.append(polygon("#337180",[Vec2(0,242),Vec2(104,181),Vec2(258,233),Vec2(385,159),Vec2(480,222),Vec2(480,300),Vec2(0,300)]))
        v.append(polygon(night,[Vec2(0,268),Vec2(143,245),Vec2(327,254),Vec2(440,208),Vec2(480,223),Vec2(480,300),Vec2(0,300)]))
        for (x,y) in [(52,57),(91,92),(142,42),(408,71),(353,24),(425,152),(41,176)] {
            v.append(ellipse("#FBD79C",Double(x),Double(y),1.6,1.6))
        }
        v.append(ellipse(dark,146,104,42,41))
        v.append(ellipse("#243658",150,99,34,34))
        v.append(ellipse(dark,162,106,35,38))
        v.append(shape("#AE4141",[.move(Vec2(204,106)),.quad(control:Vec2(126,158),to:Vec2(38,117)),
            .quad(control:Vec2(77,175),to:Vec2(187,142)),.close]))
        v.append(shape("#DF664F",[.move(Vec2(183,124)),.quad(control:Vec2(144,188),to:Vec2(59,190)),
            .quad(control:Vec2(132,219),to:Vec2(194,152)),.close]))
        v.append(ellipse(dark,219,134,78,90))
        v.append(shape(skin,[.move(Vec2(192,251)),.quad(control:Vec2(225,229),to:Vec2(207,178)),
            .line(Vec2(178,125)),.quad(control:Vec2(232,36),to:Vec2(277,82)),
            .quad(control:Vec2(298,100),to:Vec2(296,127)),.line(Vec2(313,151)),
            .quad(control:Vec2(314,156),to:Vec2(299,158)),.line(Vec2(297,195)),
            .quad(control:Vec2(297,209),to:Vec2(270,205)),.line(Vec2(257,204)),
            .line(Vec2(263,256)),.close]))
        v.append(shape(blush,[.move(Vec2(238,190)),.line(Vec2(257,204)),.line(Vec2(260,230)),
            .quad(control:Vec2(228,206),to:Vec2(226,182)),.close]))
        v.append(ellipse("#EB8C6D",260,157,15,7))
        v.append(polygon("#E38A6A",[Vec2(284,156),Vec2(297,154),Vec2(308,156),Vec2(296,159)]))
        v.append(shape(dark,[.move(Vec2(148,143)),.quad(control:Vec2(148,17),to:Vec2(263,47)),
            .quad(control:Vec2(300,57),to:Vec2(307,98)),
            .quad(control:Vec2(278,97),to:Vec2(260,75)),
            .quad(control:Vec2(249,120),to:Vec2(217,127)),.line(Vec2(211,175)),.close]))
        v.append(shape("#2B3B59",[.move(Vec2(162,109)),.quad(control:Vec2(181,26),to:Vec2(264,56)),
            .quad(control:Vec2(201,52),to:Vec2(162,109)),.close]))
        v.append(shape("#B44942",[.move(Vec2(153,129)),.quad(control:Vec2(162,47),to:Vec2(236,42)),
            .quad(control:Vec2(175,61),to:Vec2(168,142)),.close]))
        v.append(ellipse(skin,208,154,17,22))
        v.append(ellipse(blush,206,154,9,12))
        v.append(ellipse(rim,208,157,5,6))
        v.append(ellipse("#A13F42",206,181,7,7))
        v.append(polygon(rim,[Vec2(206,179),Vec2(211,191),Vec2(206,208),Vec2(201,191)]))
        v.append(shape(ink,[.move(Vec2(255,117)),.quad(control:Vec2(271,102),to:Vec2(287,114)),
            .quad(control:Vec2(271,111),to:Vec2(255,117)),.close]))
        v.append(shape("#FFF1CF",[.move(Vec2(258,127)),.quad(control:Vec2(274,121),to:Vec2(284,128)),
            .quad(control:Vec2(279,142),to:Vec2(258,127)),.close]))
        v.append(ellipse(ink,278,130,4.6,6.3))
        v.append(ellipse("#FFF1CF",280,128,1.6,1.6))
        v.append(shape(ink,[.move(Vec2(252,122)),.quad(control:Vec2(266,128),to:Vec2(277,122)),
            .line(Vec2(287,127)),.quad(control:Vec2(278,124),to:Vec2(261,130)),.close]))
        v.append(shape("#B64046",[.move(Vec2(119,300)),.quad(control:Vec2(159,242),to:Vec2(192,234)),
            .line(Vec2(273,225)),.line(Vec2(330,300)),.close]))
        v.append(polygon("#E86A4D",[Vec2(180,212),Vec2(270,234),Vec2(310,300),Vec2(278,300),Vec2(191,247)]))
        v.append(polygon(rim,[Vec2(184,224),Vec2(267,245),Vec2(302,300),Vec2(295,300),Vec2(263,249),Vec2(186,228)]))
        return sheet("月下",v,0)
    }

    private static func mouth(source:Bool, visible:Bool) -> [Layer] {
        let origin = source ? 1 : 6
        var root = Layer(name:source ? "原嘴" : "侧嘴",kind:.switchLayer,order:origin,visible:visible)
        let dark = "#512132", lip = "#BC3C48"
        let closed = sheet(source ? "闭口" : "抿唇",[
            shape(lip,[.move(Vec2(270,172)),.line(Vec2(293,168)),.quad(control:Vec2(313,173),to:Vec2(294,178)),.close]),
            polygon(dark,[Vec2(268,171),Vec2(300,172),Vec2(296,174)])
        ],origin+1,root.id)
        let oo = sheet(source ? "圆口" : "圆唇",[
            ellipse(lip,295,174,10,10),ellipse(dark,297,174,5.5,6.5)
        ],origin+2,root.id)
        let opened = sheet(source ? "张口" : "大喊",[
            shape(lip,[.move(Vec2(263,168)),.quad(control:Vec2(307,156),to:Vec2(302,178)),
                .quad(control:Vec2(300,201),to:Vec2(263,168)),.close]),
            shape(dark,[.move(Vec2(267,169)),.quad(control:Vec2(302,162),to:Vec2(298,177)),
                .quad(control:Vec2(297,195),to:Vec2(267,169)),.close]),
            polygon("#FFEAC7",[Vec2(267,169),Vec2(295,167),Vec2(296,171),Vec2(274,173)]),
            ellipse("#E66564",289,181,7,3)
        ],origin+3,root.id)
        root.childIDs = source ? [opened.id,closed.id,oo.id] : [closed.id,oo.id,opened.id]
        if source {
            root.anim.switchIndex.keys = zip(keyTimes,[1.0,2,1]).map { Keyframe(time:$0.0,value:$0.1,easing:.linear) }
        }
        return [root,closed,oo,opened]
    }

    static func project(source:Bool = false, both:Bool = false) -> Project {
        var p = Project(name:"月下 · " + (source ? "原声" : "侧声"))
        p.duration = 6; p.fps = 30; p.canvasWidth = 480; p.canvasHeight = 300; p.backgroundHex = "#132D43"
        p.layers = [plate]
        if source || both { p.layers += mouth(source:true,visible:!both) }
        if !source || both { p.layers += mouth(source:false,visible:true) }
        return p
    }
    static func mapping(_ host:Project) -> PortableAction.Mapping {
        let target = host.layers.first { $0.name == "侧嘴" }!
        return .init(layers:[sourcePath:target.id],drawings:[sourcePath:Dictionary(uniqueKeysWithValues:zip(paths,target.childIDs))])
    }
    static func expected(_ frame:Int, revised:Bool) -> String {
        if frame < 15 { return "大喊" }
        if frame < 21 && !revised || frame == 30 { return "抿唇" }
        return "圆唇"
    }
    static func visible(_ project:Project, frame:Int) -> [String] {
        let pose = Pose(project:project,time:project.frameClock.seconds(frame))
        return project.layers.filter { names.contains($0.name) && pose.isVisible($0) }.map(\.name)
    }
    static func reopen(_ project:Project, _ root:URL, _ name:String) throws -> Project {
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        let file = root.appendingPathComponent(name+".animuse-pack")
        try ProjectPack.save(project,audioURL:nil,to:file)
        let result = try ProjectPack.load(Data(contentsOf:file)).0
        try HTMExport.encode(project:result,audio:nil,options:.init(fps:30))
            .write(to:root.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
        return result
    }
}
