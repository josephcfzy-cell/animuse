import Foundation

enum MotionFixture {
    static let names = ["水青","琥珀","绛红"]
    static let edits:[CurveStudio.Edit] = [.neighborSmooth,.rangeCycle(from:0.25,to:1.25),.customNoise(amplitude:26,frequency:4,seed:73)]
    static let indices = [1,2,1]
    static let prompt = "曲线组缓动 水青 1到1秒 邻键平滑；曲线组缓动 琥珀 2到2秒 回指循环 0.25到1.25秒；曲线组缓动 绛红 1到1秒 自定义噪声 幅度26 频率4 种子73"
    static func project() throws -> Project {
        var p = Project(name:"三条时间线")
        p.canvasWidth = 240; p.canvasHeight = 120; p.duration = 4; p.fps = 24
        p.backgroundHex = "#131A2A"
        let colors = ["#5AE8BC","#FFC35D","#F24F5F"]
        let x:[[Double]] = [[0,24,112,128],[0,96,48,144],[0,56,56,152]]
        for i in names.indices {
            let center = Vec2(30,20+40*Double(i))
            let art = VectorArt(shapes:[VectorShape(fillHex:colors[i],commands:Shapes.circle(center:center,r:7))])
            var layer = Layer(name:names[i],kind:.vector,order:i,art:art,pivot:center,bounds:art.bounds)
            let times:[Double] = i == 1 ? [0,1,2,3.75] : [0,1,2,3]
            layer.anim.x.keys = times.enumerated().map { j,t in Keyframe(time:t,value:x[i][j],easing:.linear) }
            p.layers.append(layer)
            _ = try CurveStudio.group(names[i],channels:["layer:\(names[i]):x"],in:&p)
        }
        try ProjectFile.validate(p)
        return p
    }
    static func page(_ p:Project) -> String {
        HTMExport.encode(project:p,audio:nil,options:.init(fps:24,everySourceFrame:true))
    }
}
