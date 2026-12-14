import Foundation

/// Three independent drives, five animated inputs on the follower. No
/// assumptions about a production renderer or any private project files.
enum DelayFixture {
    static let command="实时跟随 风铃 源 风力 延迟4帧 混合0.75 平移；实时跟随 风铃 源 摆锤 提前2帧 混合0.5 旋转；实时跟随 风铃 源 呼吸 延迟2帧 混合1 缩放"
    static let wire = #"""
      {"actions":[
        {"preset":"fk_follow","target":"风铃","switchTo":"风力","shape":"position","from":4,"value":0.75},
        {"preset":"fk_follow","target":"风铃","switchTo":"摆锤","shape":"rotation","from":-2,"value":0.5},
        {"preset":"fk_follow","target":"风铃","switchTo":"呼吸","shape":"scale","from":2,"value":1}
      ]}
      """#
    static func make() -> Project {
        var p=Project(name:"错帧风铃")
        p.canvasWidth=300; p.canvasHeight=180; p.fps=24; p.duration=1; p.transparentBackground=true
        func key(_ a:Double,_ b:Double)->Track {
            var t=Track(defaultValue:a)
            t.setKey(time:0,value:a,easing:.linear)
            t.setKey(time:1,value:b,easing:.linear)
            return t
        }
        var x=Bone(name:"风力",head:Vec2(15,40),length:16)
        x.anim.x=key(0,96); x.anim.y=key(0,-24)
        var r=Bone(name:"摆锤",head:Vec2(15,90),length:16)
        r.anim.rotation=key(0,60)
        var s=Bone(name:"呼吸",head:Vec2(15,140),length:16)
        s.anim.scaleX=key(1,1.48); s.anim.scaleY=key(1,0.76)
        var f=Bone(name:"风铃",head:Vec2(100,90),length:35)
        f.anim.x=key(4,10); f.anim.y=key(8,2); f.anim.rotation=key(-6,6)
        f.anim.scaleX=key(1.2,0.9); f.anim.scaleY=key(0.9,1.3)
        p.bones=[x,r,s,f]
        let art=VectorArt(shapes:[
            VectorShape(fillHex:"#F45C54",commands:Shapes.circle(center:f.head,r:5)),
            VectorShape(fillHex:"#33CBA3",commands:Shapes.circle(center:f.head+Vec2(35,0),r:6)),
            VectorShape(fillHex:"#6F81EE",commands:Shapes.circle(center:f.head+Vec2(0,25),r:6))
        ])
        p.layers=[Layer(name:"风铃标记",kind:.vector,art:art,bounds:art.bounds,boundBoneIDs:[f.id],bindingMode:.rigid)]
        return p
    }
    static func edits(_ p:Project) -> [FKFollowEdit.Edit] {
        let b=p.bones, f=b[3].id
        return [.set(follower:f,source:b[0].id,frames:4,mix:0.75,group:.position),
                .set(follower:f,source:b[1].id,frames:-2,mix:0.5,group:.rotation),
                .set(follower:f,source:b[2].id,frames:2,mix:1,group:.scale)]
    }
    static func matches(_ p:Project,at frame:Int) -> Bool {
        let pose=Pose(project:p,time:Double(frame)/24)
        guard let m=pose.boneWorld[p.bones[3].id] else {return false}
        let f=Double(frame)
        let x=100 + (4+f/4)/4 + 3*max(0,f-4)
        let y=90 + (8-f/4)/4 - 0.75*max(0,f-4)
        let angle=(-6+f/2+2.5*min(24,f+2))*Double.pi/360
        let origin=Vec2(x,y)
        let sx=35*(1+0.02*max(0,f-2))
        let sy=25*(1-0.01*max(0,f-2))
        let right=origin+Vec2(cos(angle)*sx,sin(angle)*sx)
        let down=origin+Vec2(-sin(angle)*sy,cos(angle)*sy)
        return m.apply(.zero).distance(to:origin)<1e-7 && m.apply(Vec2(35,0)).distance(to:right)<1e-7 &&
               m.apply(Vec2(0,25)).distance(to:down)<1e-7
    }
}
