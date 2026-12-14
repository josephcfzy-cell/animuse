import Foundation

/// Shared calibration stage for the editor and conversation tests. The
/// optical drivers and authored camera keys are separate editable tracks.
enum SmartLensFixture: String, CaseIterable {
    case orbit, parallel, iris

    var rows: [(SmartProperty,Double)] {
        switch self {
        case .orbit:
            return [(.cameraYaw,-3),(.cameraPitch,1),(.cameraRoll,5),
                    (.cameraOrbitYaw,15),(.cameraOrbitPitch,-4),(.cameraDolly,0.8),(.cameraFOV,-7)]
        case .parallel: return [(.cameraFocus,7),(.cameraBlur,14),(.cameraPerspective,0.8)]
        case .iris: return [(.cameraFocus,7),(.cameraIris,-1.5),(.cameraFocalMM,56),(.cameraSensorMM,-20)]
        }
    }
    var prompt: String {
        let commands = rows.map { key,delta in
            "智能骨通道 相机 驱动 运镜 角度60 " + key.optic!.title + " 增量" + String(delta) + " 线性"
        } + ["智能骨转盘 运镜 2秒 角度60 线性"]
        return commands.joined(separator:"；")
    }
    var wire: String {
        let commands = rows.map { key,delta in
            #"{"preset":"smart_channel","target":"camera","switchTo":"运镜","rotate":60,"shape":"\#(key.rawValue)","value":\#(delta),"ease":"linear"}"#
        } + [#"{"preset":"smart_driver","target":"运镜","from":2,"rotate":60,"ease":"linear"}"#]
        return #"{"actions":["# + commands.joined(separator:",") + "]}"
    }

    func base() -> Project {
        func square(_ name:String,_ hex:String,_ x:Double,_ y:Double,_ side:Double,_ z:Double,_ order:Int) -> Layer {
            let rect = Rect(center:Vec2(x,y),size:Vec2(side,side))
            let art = VectorArt(shapes:[VectorShape(fillHex:hex,commands:Shapes.rect(rect))])
            var layer = Layer(name:name,kind:.vector,order:order,art:art,pivot:rect.center,bounds:rect)
            layer.planeDistance = z
            return layer
        }
        func keys(_ a:Double,_ b:Double) -> Track {
            Track(defaultValue:a,keys:[Keyframe(time:0,value:a,easing:.linear),Keyframe(time:2,value:b,easing:.linear)])
        }
        var p = Project(name:"运镜标尺 · " + rawValue)
        p.canvasWidth = 640; p.canvasHeight = 360; p.fps = 24; p.duration = 2.25
        p.transparentBackground = false; p.backgroundHex = "#000000"
        p.bones = [Bone(name:"运镜",head:Vec2(76,300))]
        p.layers = [square("远标","#0000FF",510,288,42,15,0),
                    square("中标","#00FF00",320,180,14,10,1),
                    square("近标","#FF0000",210,132,22,7,2)]
        var lens = MultiplaneCamera(aperture:8,perspective:0.1,focus:keys(7,8))
        switch self {
        case .orbit:
            var rig = Camera3D()
            rig.fov = keys(61,63); rig.roll = keys(-1,1)
            lens.camera3D = rig; lens.aperture = 0
        case .iris:
            lens.perspective = 0.6
            lens.photoDefocus = PhotographicDefocus(focalMM:140,fNumber:1.8,sensorMM:44,irisStops:keys(1.8,4))
        case .parallel: break
        }
        p.camera.multiplane = lens
        return p
    }

    func record(_ project:inout Project) throws {
        let driver = project.bones[0].id
        for (key,delta) in rows {
            try project.setSmartChannel(target:nil,driver:driver,property:key,angle:60,delta:delta)
        }
        try project.keySmartDriver(driver:driver,angle:60,time:2)
    }

    func save(_ project: Project, route:String, dir:URL) throws -> Project {
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let prefix = dir.appendingPathComponent(route + "-" + rawValue)
        let file = prefix.appendingPathExtension("animuse-pack")
        try ProjectPack.save(project,audioURL:nil,to:file)
        let opened = try ProjectPack.load(Data(contentsOf:file)).0
        let html = HTMExport.encode(project:opened,audio:nil,options:.init(fps:24))
        guard html.contains("ANIMUSE-RUNTIME-END") else { throw SmartDialError.capture }
        try Data(html.utf8).write(to:prefix.appendingPathExtension("html"))
        return opened
    }
}
