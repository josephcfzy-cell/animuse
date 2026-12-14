import Foundation

/// The exact base and reviewed edits are shared by the native and chat hosts.
/// The expected coordinates below depend only on authored input points.
enum LiveTargetFixture {
    static let names = ["北灯","红门","青标","东灯","西灯","蓝光","星环","南门"]
    static let start = [Vec2(261,111),Vec2(285,184),Vec2(300,73),Vec2(265,218),
                        Vec2(321,130),Vec2(289,92),Vec2(244,174),Vec2(306,161)]
    static let delta = [Vec2(9,-14),Vec2(-14,-8),Vec2(12,21),Vec2(19,-22),
                        Vec2(-8,20),Vec2(-13,14),Vec2(6,-21),Vec2(11,9)]
    static let tip = "云台末端"
    static let axes = [1.0,2,3,4,5,6,7,8]
    static let editTime = 1.25
    static let edited = Vec2(311,197)
    static let commands = [
        "第0.25秒IK链 云台末端 实时牵引 北灯:1,红门:3 过渡0.5秒 平滑",
        "第1秒IK链 云台末端 实时牵引 北灯:1,红门:2,青标:3,东灯:4,西灯:5,蓝光:6,星环:7,南门:8 过渡0.5秒 线性",
        "第1.75秒IK链 云台末端 实时牵引 青标:1",
        "第1.25秒IK链 云台末端 手柄 红门 位置 311,197"
    ]
    static let prompt = commands.joined(separator:"；")
    static let wire = #"""
    {"actions":[
      {"preset":"ik_retarget","target":"云台末端","shape":"mix","text":"北灯:1,红门:3","start":0.25,"value":0.5},
      {"preset":"ik_retarget","target":"云台末端","shape":"mix","text":"北灯:1,红门:2,青标:3,东灯:4,西灯:5,蓝光:6,星环:7,南门:8","start":1,"value":0.5,"ease":"linear"},
      {"preset":"ik_retarget","target":"云台末端","shape":"mix","text":"青标:1","start":1.75,"value":0},
      {"preset":"ik_key","target":"云台末端","shape":"position","switchTo":"红门","start":1.25,"x":311,"y":197}
    ]}
    """#

    static func make() throws -> Project {
        var p = Project(name:"航标交接 · Live transfer")
        p.duration = 2; p.fps = 24; p.canvasWidth = 448; p.canvasHeight = 288
        p.backgroundHex = "#121B2B"; p.backgroundGradient = Gradient(fromHex:"#1A3248",toHex:"#091320",angleDeg:32)
        var chain = [Bone]()
        for (i,len) in [56.0,54,52,50].enumerated() {
            let parent = chain.last
            chain.append(Bone(name:i == 3 ? tip : "云台臂\(i+1)",parentID:parent?.id,
                              head:parent.map { Vec2($0.length,0) } ?? Vec2(130,140),length:len))
        }
        let rest = Pose(project:{ var draft = p; draft.bones = chain; return draft }(),time:0)
        var handles = [Bone]()
        for i in names.indices {
            var h = Bone(name:names[i],head:start[i],length:16,restAngle:-90,colorHex:"#82ADE4",isIKTarget:true)
            IK.setChainKey(delta[i].x,at:2,on:&h.anim.x)
            IK.setChainKey(delta[i].y,at:2,on:&h.anim.y)
            handles.append(h)
            let mark = VectorArt(shapes:[
                VectorShape(fillHex:"#121C33",strokeHex:"#43617D",strokeWidth:2,commands:Shapes.circle(center:h.head,r:6)),
                VectorShape(fillHex:"#88B5D3",commands:Shapes.circle(center:h.head,r:2.5))
            ])
            p.layers.append(Layer(name:names[i]+" · 轨迹",kind:.vector,order:10+i,art:mark,bounds:mark.bounds,
                                  boundBoneIDs:[h.id],bindingMode:.rigid))
        }
        p.bones = chain + handles
        try IK.configureChain(tipID:chain[3].id,count:4,targetID:handles[0].id,in:&p)
        var rules = [VectorShape]()
        let extent = Rect(minX:0,minY:0,maxX:448,maxY:288)
        for x in stride(from:16,through:432,by:16) {
            rules.append(VectorShape(fillHex:"#00000000",strokeHex:"#49658546",strokeWidth:1,
                                     commands:[.move(Vec2(Double(x),24)),.line(Vec2(Double(x),264))]))
        }
        for y in stride(from:24,through:264,by:16) {
            rules.append(VectorShape(fillHex:"#00000000",strokeHex:"#49658546",strokeWidth:1,
                                     commands:[.move(Vec2(16,Double(y))),.line(Vec2(432,Double(y)))]))
        }
        rules += [VectorShape(fillHex:"#111D32",strokeHex:"#324C66",strokeWidth:3,
                              commands:Shapes.circle(center:Vec2(130,140),r:43)),
                  VectorShape(fillHex:"#0F192B",strokeHex:"#84BBBF",strokeWidth:1.8,
                              commands:Shapes.circle(center:Vec2(130,140),r:36)),
                  VectorShape(fillHex:"#435978",strokeHex:"#18283C",strokeWidth:4,
                              commands:Shapes.circle(center:Vec2(130,140),r:21))]
        p.layers.insert(Layer(name:"航标站",kind:.vector,order:0,art:VectorArt(shapes:rules),bounds:extent),at:0)
        let palette = ["#30546E","#377C97","#52A5AA","#83CEC4"]
        for (i,b) in chain.enumerated() {
            let a = rest.boneHead(b), z = rest.boneTail(b), w = 25 - Double(i)*4
            let arm = VectorArt(shapes:[
                VectorShape(fillHex:"#0B1324",commands:Shapes.capsule(from:a,to:z,width:w+5)),
                VectorShape(fillHex:palette[i],commands:Shapes.capsule(from:a,to:z,width:w)),
                VectorShape(fillHex:"#9FDCC2",commands:Shapes.capsule(from:a.lerp(z,0.22),to:a.lerp(z,0.75),width:2)),
                VectorShape(fillHex:"#15243B",commands:Shapes.circle(center:a,r:w*0.34)),
                VectorShape(fillHex:"#76C2D4",commands:Shapes.circle(center:a,r:w*0.15))
            ])
            p.layers.append(Layer(name:b.name,kind:.vector,order:30+i,art:arm,bounds:arm.bounds,boundBoneIDs:[b.id],bindingMode:.rigid))
        }
        let endpoint = rest.boneTail(chain[3])
        let ring = VectorArt(shapes:[
            VectorShape(fillHex:"#151F32",strokeHex:"#DCE6D3",strokeWidth:2.5,commands:Shapes.circle(center:endpoint,r:13)),
            VectorShape(fillHex:"#FF4257",commands:Shapes.circle(center:endpoint,r:8))
        ])
        p.layers.append(Layer(name:"末端传感器",kind:.vector,order:50,art:ring,bounds:ring.bounds,
                              boundBoneIDs:[chain[3].id],bindingMode:.rigid))
        try ProjectFile.validate(p)
        return p
    }

    static func moves(_ p:Project) -> [[IKChain.Target]] {
        let ids = names.map { name in p.bones.first(where:{ $0.name == name })!.id }
        return [[.init(id:ids[0],weight:1),.init(id:ids[1],weight:3)],
                zip(ids,axes).map { .init(id:$0,weight:$1) },
                [.init(id:ids[2])]]
    }

    static func position(_ i:Int,_ t:Double,keyed:Bool) -> Vec2 {
        if i == 1 && keyed {
            return t <= editTime ? start[i].lerp(edited,t/editTime) :
                edited.lerp(start[i]+delta[i],(t-editTime)/(2-editTime))
        }
        return start[i]+delta[i]*(t/2)
    }

    static func expected(_ t:Double,keyed:Bool = true) -> Vec2 {
        let a = position(0,t,keyed:keyed)
        let b = (a+position(1,t,keyed:keyed)*3)/4
        var all = Vec2.zero
        for i in names.indices { all = all + position(i,t,keyed:keyed)*Double(i+1) }
        all = all/36
        if t < 0.25 { return a }
        if t < 0.75 {
            let u = (t-0.25)*2
            return a.lerp(b,u*u*(3-2*u))
        }
        if t < 1 { return b }
        if t < 1.5 { return b.lerp(all,(t-1)*2) }
        if t.nextUp < 1.75 { return all }
        return position(2,t,keyed:keyed)
    }

    static func publish(_ project:Project,to output:URL) throws {
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let pack = output.appendingPathComponent("Live-Targets.animuse-pack")
        try ProjectPack.save(project,audioURL:nil,to:pack)
        let p = try ProjectPack.load(Data(contentsOf:pack)).0
        let page = HTMExport.encode(project:p,audio:nil,options:.init(fps:24))
        try Data(page.utf8).write(to:output.appendingPathComponent("Live-Targets.html"))
        let manifest = (0..<48).map { f -> [Double] in
            let point = expected(Double(f)/24)
            return [point.x,point.y]
        }
        try JSONEncoder().encode(manifest).write(to:output.appendingPathComponent("live-expected.json"))
        try Data(prompt.utf8).write(to:output.appendingPathComponent("request.txt"))
    }
}
