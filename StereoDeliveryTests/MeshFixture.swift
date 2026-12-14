import Foundation

enum StereoMeshFixture {
    static let baseMM = 400.0
    static let radius = 0.42
    static let caption = "立体搭景"
    static let stereoPrompt = "立体相机 眼距400毫米 会聚10米 独立"
    static let meshPrompt = "三维投影 立体搭景 工程镜头 0.42"

    static func stage() throws -> (Project, UUID) {
        var p = Project(name:"Stereo mesh projection")
        p.canvasWidth = 640; p.canvasHeight = 360; p.duration = 1; p.fps = 24
        try Camera3DEdit.enable(true).apply(to:&p,at:0)
        var mesh = try MeshStage.make(shape:"quad",in:p)
        mesh.frames = 4; mesh.side = 192
        for _ in 0..<5 { try mesh.appendObject(MeshStage.make(shape:"quad",in:p)) }
        var layout = mesh.scene!
        layout.primary = MeshStage.Spatial(position:.init(-0.37,0.48,0.72),scale:.init(repeating:0.19))
        layout.objects[0].pose = MeshStage.Spatial(position:.init(0.05,0.02,0),scale:.init(repeating:0.19))
        layout.objects[1].pose = MeshStage.Spatial(position:.init(0.40,-0.45,-0.77),scale:.init(repeating:0.19))
        // An aligned blocker in front of two magenta lobes reveals a
        // different side in each eye. It cannot be emulated by translating a flat PNG.
        layout.objects[2].pose = MeshStage.Spatial(position:.init(0.33,0.38,0.84),scale:.init(0.065,0.18,1))
        layout.objects[3].pose = MeshStage.Spatial(position:.init(0.47,0.54,-0.64),scale:.init(0.12,0.22,1))
        // A second red square at a wide angle makes aperture changes measurable.
        layout.objects[4].pose = MeshStage.Spatial(position:.init(-0.45,-0.24,0.70),scale:.init(repeating:0.19))
        mesh.scene = layout
        for (i,color) in ["#FF0000","#00FF00","#0040FF","#373737","#FF00DD","#FF8000"].enumerated() {
            try mesh.setObjectColor(i,color:color)
        }
        mesh.projectRadius = radius
        let id = try mesh.bake(name:caption,in:&p)
        // Move the actual camera after the mono bake. Stereo must not use
        // that old picture even where the *same* drawing remains selected.
        for (channel,end) in [(Camera3DEdit.Channel.yaw,4.0),(.pitch,-5.0),(.roll,14.0),(.dolly,0.6)] {
            try Camera3DEdit.key(channel,channel.initial).apply(to:&p,at:0)
            try Camera3DEdit.key(channel,end).apply(to:&p,at:p.frameClock.seconds(3))
        }
        return (p,id)
    }
}
