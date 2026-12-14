import Foundation

/// Same input document, command wire and native controls for both hosts.
/// The first source expands to several pressure slots. The next two initially
/// share a keyed ramp, so a display-index or shared-style edit is observable.
enum ScopedFixture25 {
    static func make() -> Project {
        var p = Project(name:"分色拨杆 · 潮汐")
        p.canvasWidth = 320; p.canvasHeight = 192; p.fps = 24; p.duration = 2.25
        p.backgroundHex = "#000000"; p.transparentBackground = false
        p.bones = [Bone(name:"潮汐",head:Vec2(20,180),length:42)]
        func ramp(_ a:String,_ b:String) -> Gradient {
            Gradient(stops:[.init(offset:0,hex:a),.init(offset:0.5,hex:b),.init(offset:1,hex:"#90B0D0")],
                     start:Vec2(0,0.5),end:Vec2(1,0.5))
        }
        let blue = ramp("#305070","#6080A0"), ice = ramp("#6080A0","#90B0D0")
        let shared = PaintStyle(name:"海",base:blue,keys:[.init(time:2,gradient:ice)])
        func tile(_ x:Double) -> VectorShape {
            var shape = VectorShape(fillHex:"#FFFFFF",strokeHex:"#D8D8D8",strokeWidth:4,
                                    commands:Shapes.rect(Rect(minX:x,minY:24,maxX:x+120,maxY:120)),gradient:blue)
            shape.paintStyle = shared
            return shape
        }
        var pen = VectorShape(fillHex:"#00000000",strokeHex:"#206080",strokeWidth:4,
                              commands:[.move(Vec2(24,152)),.line(Vec2(160,152)),.line(Vec2(296,152))])
        var ink = InkProfile()
        ink.stops = [InkStop(command:0,width:0,hex:"#206080"),
                     InkStop(command:1,width:10,hex:"#206080"),
                     InkStop(command:2,width:4,hex:"#206080")]
        pen.ink = ink
        let art = VectorArt(shapes:[pen,tile(24),tile(176)])
        p.layers = [Layer(name:"海报",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)]
        return p
    }

    static let prompt = [
        "智能骨通道 海报 驱动 潮汐 角度60 填色红 增量150 线性",
        "智能骨通道 海报 驱动 潮汐 角度60 形状1 填色红 增量-100 线性",
        "智能骨通道 海报 驱动 潮汐 角度60 形状1 色标1 填色红 增量-40 线性",
        "智能骨通道 海报 驱动 潮汐 角度-60 形状1 色标0 填色蓝 增量90 线性",
        "智能骨通道 海报 驱动 潮汐 角度60 形状0 线宽 增量12 线性",
        "智能骨通道 海报 驱动 潮汐 角度-60 形状0 线色红 增量150 线性",
        "智能骨转盘 潮汐 0秒 角度-60 线性","智能骨转盘 潮汐 2秒 角度60 线性"
    ].joined(separator:"；")
    static let wire = #"""
    {"actions":[
      {"preset":"smart_channel","target":"海报","switchTo":"潮汐","rotate":60,"shape":"fillR","value":150,"ease":"linear"},
      {"preset":"smart_channel","target":"海报","switchTo":"潮汐","rotate":60,"shape":"fillR","text":"shape:1","value":-100,"ease":"linear"},
      {"preset":"smart_channel","target":"海报","switchTo":"潮汐","rotate":60,"shape":"fillR","text":"shape:1/stop:1","value":-40,"ease":"linear"},
      {"preset":"smart_channel","target":"海报","switchTo":"潮汐","rotate":-60,"shape":"fillB","text":"shape:1/stop:0","value":90,"ease":"linear"},
      {"preset":"smart_channel","target":"海报","switchTo":"潮汐","rotate":60,"shape":"strokeWidth","text":"shape:0","value":12,"ease":"linear"},
      {"preset":"smart_channel","target":"海报","switchTo":"潮汐","rotate":-60,"shape":"strokeR","text":"shape:0","value":150,"ease":"linear"},
      {"preset":"smart_driver","target":"潮汐","from":0,"rotate":-60,"ease":"linear"},
      {"preset":"smart_driver","target":"潮汐","from":2,"rotate":60,"ease":"linear"}
    ]}
    """#

    static func record(_ p:inout Project) throws {
        let id = p.layers[0].id, b = p.bones[0].id
        try p.setSmartChannel(target:id,driver:b,property:.fillR,angle:60,delta:150)
        try p.setSmartChannel(target:id,driver:b,property:.fillR,angle:60,delta:-100,scope:.init(shape:1))
        try p.setSmartChannel(target:id,driver:b,property:.fillR,angle:60,delta:-40,scope:.init(shape:1,stop:1))
        try p.setSmartChannel(target:id,driver:b,property:.fillB,angle:-60,delta:90,scope:.init(shape:1,stop:0))
        try p.setSmartChannel(target:id,driver:b,property:.strokeWidth,angle:60,delta:12,scope:.init(shape:0))
        try p.setSmartChannel(target:id,driver:b,property:.strokeR,angle:-60,delta:150,scope:.init(shape:0))
        try p.keySmartDriver(driver:b,angle:-60,time:0)
        try p.keySmartDriver(driver:b,angle:60,time:2)
    }
}
