import Foundation

/// Two parallel cards inside one track, each with a different distance. A
/// single sheet blur cannot rack focus between the shared and outer edges.
enum MeshDepthFixture {
    static let prompt = "从7米移焦到13米 持续0.5秒；三维投影 双灯 网格景深 开启"
    static let wire = #"""
    {"actions":[{"preset":"rack_focus","from":7,"value":13,"duration":0.5},
                {"preset":"mesh_adjust","target":"双灯","shape":"projectdof","value":1}]}
    """#
    static func stage() throws -> (Project,UUID) {
        var p = Project(name:"双灯 · 网格移焦")
        p.canvasWidth = 240; p.canvasHeight = 240
        p.fps = 4; p.duration = p.frameClock.seconds(3)
        p.transparentBackground = false; p.backgroundHex = "#11172D"
        try Camera3DEdit.enable(true).apply(to:&p,at:0)
        try PhotographicDepthEdit.apply(.lens(focalMM:200,fNumber:1.6,sensorMM:16),in:&p)
        try PhotographicDepthEdit.apply(.iris(blades:5,angle:0,squeeze:1),in:&p)
        var mesh = try MeshStage.make(shape:"quad",in:p)
        mesh.side = 192; mesh.frames = 3; mesh.light = 0; mesh.yaw = 0; mesh.pitch = 0
        mesh.projectRadius = 0.24; mesh.color = "#FF0000"
        var far = mesh; far.color = "#0000FF"
        try mesh.appendObject(far)
        let unit = 192.0*0.24, height = unit*20.0*tan(Double.pi/6)/240.0
        let bounds:[(Double,Double,Double,Double)] = [(7,82,116,52),(13,63,183,63)]
        for (i,card) in bounds.enumerated() {
            let (d,left,right,top) = card, scale = d/(10*unit)
            let x = ((left+right)*0.5-120)*scale, z = (10-d)/height
            let sx = (right-left)*0.5*sqrt(2.0)*scale, sy = (120-top)*sqrt(2.0)*scale
            for (channel,value) in [("x",x),("y",0.0),("z",z),("sx",sx),("sy",sy),("sz",1.0)] {
                try mesh.setSceneValue(object:i,channel:channel,value:value)
            }
        }
        let id = try mesh.bake(name:"双灯",in:&p)
        return (p,id)
    }
    static func focus(_ p: inout Project) {
        MultiplaneEdit.focus(7).apply(to:&p,at:0)
        MultiplaneEdit.toggleKey.apply(to:&p,at:0)
        MultiplaneEdit.focus(13).apply(to:&p,at:0.5)
    }
}
