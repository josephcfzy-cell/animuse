import Foundation

/// Two rigid cards in one track, at identical X and different Z. No object
/// animation: a constant-view billboard cannot produce the opposing disparity.
enum ProjectCameraFixture {
    static let prompt = "0.5秒 三维镜头 水平环绕 24度；三维投影 双星 工程镜头 0.24"
    static let wire = #"""
    {"actions":[{"preset":"camera3d","shape":"key","switchTo":"orbitYaw","value":24,"start":0.5},
                {"preset":"mesh_adjust","target":"双星","shape":"projectcamera","value":0.24}]}
    """#
    static let moves: [(Camera3DEdit.Channel,Double,Double)] = [
        (.yaw,-4,4),(.pitch,-1,1),(.roll,-8,8),(.orbitYaw,-24,24),(.orbitPitch,-5,5),
        (.dolly,-1.2,1.2),(.fov,62,54)
    ]
    static func stage() throws -> (Project,UUID) {
        var p = Project(name:"双星 · 工程镜头")
        p.canvasWidth = 480; p.canvasHeight = 480
        p.fps = 24; p.duration = p.frameClock.seconds(13)
        p.transparentBackground = false; p.backgroundHex = "#11172D"
        for (channel,a,b) in moves {
            try Camera3DEdit.key(channel,a).apply(to:&p,at:0)
            try Camera3DEdit.easing(channel,.linear).apply(to:&p,at:0)
            if channel != .orbitYaw { try Camera3DEdit.key(channel,b).apply(to:&p,at:0.5) }
        }
        var mesh = try MeshStage.make(shape:"quad",in:p)
        mesh.side = 256; mesh.frames = 13; mesh.light = 0
        mesh.color = "#FF3022"
        var far = mesh; far.color = "#16EFFF"
        try mesh.appendObject(far)
        for id in 0..<2 {
            let sign = id == 0 ? 1.0 : -1.0
            for (channel,value) in [("x",0.0),("y",0.57*sign),("z",0.72*sign),("sx",0.65),("sy",0.38),("sz",1.0)] {
                try mesh.setSceneValue(object:id,channel:channel,value:value)
            }
        }
        let id = try mesh.bake(name:"双星",in:&p)
        return (p,id)
    }
    static func completeOrbit(_ p: inout Project) throws {
        try Camera3DEdit.key(.orbitYaw,24).apply(to:&p,at:0.5)
    }

    static func write(_ p: Project, to folder: URL, name: String) throws -> Project {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let file = folder.appendingPathComponent(name + ".animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:file)
        let copy = try ProjectPack.load(Data(contentsOf:file)).0
        let html = HTMExport.encode(project:copy,audio:nil,options:.init(fps:24,everySourceFrame:true))
        try html.write(to:folder.appendingPathComponent(name + ".html"),atomically:true,encoding:.utf8)
        return copy
    }

    static func samples(_ p:Project,id:UUID) throws -> (Int,Double) {
        guard let l = p.layer(id), let m = l.meshStage, let r = m.projectRadius else { throw MeshStage.Failure.input }
        var maxError = 0.0, count = 0
        for i in 0..<m.frames {
            let t = p.frameClock.seconds(i)
            let pose = Pose(project:p,time:t)
            guard let lens = pose.depthPlanes?.frame, let depth = pose.depthPlanes?[id]?.distance,
                  let a = pose.layerTransform[id], let eye = try m.stageEye(frame:i,root:l,in:p)
            else { throw MeshStage.Failure.stageCamera }
            let factor = r*l.bounds.width
            let scaleZ = factor * lens.metresPerPixel * sqrt(abs(a.a*a.d-a.b*a.c))
            for index in 0..<m.objectCount {
                for v in try m.worldPoints(m.sceneObject(index),frame:i) {
                    let q = try eye.project(v)
                    let s = a.apply(l.bounds.center + Vec2(-q.x/q.z,q.y/q.z)*l.bounds.width)
                    let w = a.apply(l.bounds.center + Vec2(v.x,-v.y)*factor)
                    guard let delivered = lens.plane(at:depth).screen(s),
                          let true3D = lens.plane(at:depth-scaleZ*v.z).screen(w)
                    else { throw MeshStage.Failure.stageFraming }
                    let dx = delivered.x-true3D.x, dy = delivered.y-true3D.y
                    maxError = max(maxError,hypot(dx,dy)); count += 1
                }
            }
        }
        return (count,maxError)
    }
}
