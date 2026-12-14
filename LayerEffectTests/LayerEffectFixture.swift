import Foundation

enum LayerEffectFixture {
    static let names = ["影","光","边","雾"]
    static let phrase = """
    图层效果键 影 0帧 阴影 2 #FF0000 偏移-24,12 线性；图层效果键 影 24帧 阴影 2 #FFFF00 偏移24,12 保持；
    图层效果键 光 0帧 发光 4 #0000FF 线性；图层效果键 光 24帧 发光 24 #00FFFF 线性；
    图层效果键 边 0帧 描边 2 #FF00FF 缓入缓出；图层效果键 边 24帧 描边 12 #00FF00 线性；
    图层效果键 雾 0帧 模糊 0 线性；图层效果键 雾 24帧 模糊 16 线性
    """
    static let wire = #"""
    {"actions":[
      {"preset":"layer_fx","target":"影","from":0,"shape":"shadow","text":"linear","size":2,"x":-24,"y":12,"color":"#FF0000"},
      {"preset":"layer_fx","target":"影","from":24,"shape":"shadow","text":"hold","size":2,"x":24,"y":12,"color":"#FFFF00"},
      {"preset":"layer_fx","target":"光","from":0,"shape":"glow","text":"linear","size":4,"x":0,"y":0,"color":"#0000FF"},
      {"preset":"layer_fx","target":"光","from":24,"shape":"glow","text":"linear","size":24,"x":0,"y":0,"color":"#00FFFF"},
      {"preset":"layer_fx","target":"边","from":0,"shape":"outline","text":"smooth","size":2,"x":0,"y":0,"color":"#FF00FF"},
      {"preset":"layer_fx","target":"边","from":24,"shape":"outline","text":"linear","size":12,"x":0,"y":0,"color":"#00FF00"},
      {"preset":"layer_fx","target":"雾","from":0,"shape":"blur","text":"linear","size":0,"x":0,"y":0},
      {"preset":"layer_fx","target":"雾","from":24,"shape":"blur","text":"linear","size":16,"x":0,"y":0}
    ]}
    """#
    static func source() -> Project {
        var p = Project(name:"折光 · 四通道")
        p.canvasWidth = 448; p.canvasHeight = 192; p.duration = 1.25; p.fps = 24
        p.transparentBackground = false; p.backgroundHex = "#000000"
        for i in names.indices {
            let x = Double(56+112*i)
            let box = Rect(minX:x-20,minY:76,maxX:x+20,maxY:116)
            let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(box))])
            p.layers.append(Layer(name:names[i],kind:.vector,order:i,art:art,pivot:box.center,bounds:art.bounds))
        }
        return p
    }
    /// Independent of either controller, verify pre-raster samples and stable
    /// bounds at every project frame, including held tails and reverse seeks.
    static func verify(_ p:Project) -> Bool {
        guard p.layers.count == 4, p.layers.allSatisfy({ $0.effects?.keys?.count == 2 }) else { return false }
        for f in (0...29).reversed() {
            let t = p.frameClock.seconds(f), u = min(1,Double(f)/24)
            let pose = Pose(project:p,time:t)
            let frames = p.layers.compactMap { RenderInputs.effectFrame(layer:$0,pose:pose) }
            guard frames.count == 4 else { return false }
            for i in frames.indices where frames[i].effects.padding != p.layers[i].effectSettings.padding { return false }
            let fx = frames.map(\.effects)
            let soft = u*u*(3-2*u)
            guard fx[0].shadow && abs(fx[0].shadowOffset.x - (-24+48*u)) < 1e-7, fx[0].shadowOffset.y == 12,
                  fx[1].glow && abs(fx[1].glowRadius - (4+20*u)) < 1e-7,
                  fx[2].outline && abs(fx[2].outlineWidth - (2+10*soft)) < 1e-7,
                  abs(fx[3].blur - 16*u) < 1e-7 else { return false }
            if f == 12 && (fx[0].shadowColorHex != "#FF8000" || fx[1].glowColorHex != "#0080FF" ||
                           fx[2].outlineColorHex != "#808080") { return false }
        }
        return true
    }
    static func write(_ p:Project,folder:URL,label:String) throws -> Project {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let pack = folder.appendingPathComponent(label + ".animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:pack)
        let copy = try ProjectPack.load(Data(contentsOf:pack)).0
        let html = HTMExport.encode(project:copy,audio:nil,options:.init(fps:24))
        try html.write(to:folder.appendingPathComponent(label + ".html"),atomically:true,encoding:.utf8)
        for f in [0,6,12,18,24,29] {
            try StandaloneSVG.encode(copy,time:copy.frameClock.seconds(f))
                .write(to:folder.appendingPathComponent("\(label)-\(f).svg"))
        }
        return copy
    }
}
