import Foundation

/// Editable artist-supplied variants, not runtime mirroring. Both profiles
/// have independent bones, contact poses and nested expression switches.
struct HarborRun {
    // GroundedGaitTests reuses this original artwork, not these hand-keyed
    // strides. The default keeps the nested-selection control case intact.
    var manualStride = true
    var p = Project(name:"潮汐邮差 · Eight Directions")
    let home = Vec2(216,220)
    var motion = Bone(name:"公共走位",head:Vec2(216,220),length:22)
    let dark = "#112537", shadow = "#0F2034", cream = "#FFE9AD", gold = "#FAAD3D", ember = "#DF5B30"
    let signal = "#45F6D5", indigo = "#223F55", teal = "#267878", pearl = "#F4FFFF"
    var ankle: [String:UUID] = [:]
    var poses: [RigFacing:UUID] = [:]
    mutating func pane(_ name:String, _ order:Int, _ marks:[VectorShape], _ bone:Bone? = nil, _ d:Double = 1) {
        var art = VectorArt(shapes:marks)
        if bone != nil { art = art.transformed(by: .translation(home) * .scale(d,1)) }
        var l = Layer(name:name,kind:.vector,order:order,art:art,pivot:art.bounds.center,bounds:art.bounds)
        if let b = bone { l.boundBoneIDs = [b.id]; l.bindingMode = .rigid }
        p.layers.append(l)
    }
    func oval(_ color:String, _ x:Double,_ y:Double,_ a:Double,_ b:Double,_ alpha:Double=1) -> VectorShape {
        .init(fillHex:color,commands:Shapes.ellipse(center:Vec2(x,y),rx:a,ry:b),opacity:alpha)
    }
    func poly(_ color:String, _ values:[Double], _ tension:Double=0) -> VectorShape {
        let pts = stride(from:0,to:values.count,by:2).map { Vec2(values[$0],values[$0+1]) }
        return .init(fillHex:color,commands:tension == 0 ? Shapes.polygon(pts) : PathBuilder.smoothPath(pts,closed:true,tension:tension))
    }
    func box(_ color:String,_ x:Double,_ y:Double,_ w:Double,_ h:Double) -> VectorShape {
        poly(color,[x,y,x+w,y,x+w,y+h,x,y+h])
    }
    mutating func landscape() {
        p.backgroundGradient = Gradient(fromHex:"#174359",toHex:"#FBBA77",angleDeg:90)
        var sky = [oval("#FFE4AD",455,120,112,112,0.22),oval("#FFF0B9",455,120,91,91)]
        for i in 0..<7 {
            let y = 149 + 11 * Double(i)
            sky.append(box("#F2AA75",352,y,206,1+Double(i)))
        }
        sky += [poly("#427284",[-4,190, 1,106, 90,128, 128,100, 235,149, 311,133, 420,173, 540,143, 601,112, 642,124, 643,226, -4,225]),
                poly("#2C5A70",[-3,226,-3,149,84,164,101,154,163,183,280,177,341,154,455,187,517,154,625,181,647,151,647,220]),
                box("#73A19B",0,208,640,59)]
        var rng = SeededRandom(seed:89)
        for _ in 0..<85 {
            let x = rng.range(0,640), y = rng.range(209,264), w = rng.range(3,40)
            sky.append(box(abs(x-452)<48 ? "#FFE8A3":"#A6BDA7",x,y,w,rng.range(0.3,1.5)))
        }
        for i in 0..<18 {
            let x = Double(i)*40 - 2, y = rng.range(176,205)
            sky.append(box("#234658",x,y,rng.range(10,45),209-y))
            if i%3==0 { sky.append(box("#FBBC69",x+4,y+5,3,4)) }
        }
        for x:Double in [58,565] {
            sky += [box("#173548",x,60,6,224),box("#173548",x-25,74,59,4),box("#173548",x-16,88,40,3)]
            for n in [-16,0,15] { sky.append(box("#1B3D4D",x+Double(n),65,4,10)) }
        }
        for y:Double in [73,87] {
            let line = [PathCommand.move(Vec2(-10,y+19)),.quad(control:Vec2(45,y+5),to:Vec2(58,y)),
                        .quad(control:Vec2(316,y+115),to:Vec2(565,y)),.line(Vec2(654,y+12))]
            sky.append(.init(fillHex:"#00000000",strokeHex:"#173548",strokeWidth:1.5,commands:line))
        }
        for i in 0..<4 {
            let x = 357 + Double(i)*25, y = 53 + Double(i%3)*9
            sky.append(poly("#264757",[x-8,y-3, x,y, x+9,y-4, x,y+2],0.38))
        }
        pane("湾岸 · 夕照与电线",-30,sky)
        var deck = [box("#132942",0,262,640,98),box("#63888C",0,263,640,51),box("#FBD48A",0,263,640,2)]
        for x in stride(from:0.0,through:640.0,by:56.0) {
            deck += [box("#19384B",x,222,4,42),poly("#436876",[x,266,x+1,266,x+20,314,x+17,314])]
        }
        deck += [box("#204155",0,222,640,4),box("#FFE887",0,221,640,1),
                 box("#274A58",0,302,640,3),box("#FFCE75",0,311,640,2),box("#285061",0,334,640,2)]
        for i in 0..<20 { deck.append(box("#386277",Double(i)*35,324,22,1)) }
        pane("码头 · 木板与栏杆",-20,deck)
        pane("走位投影",-10,[oval("#152E48",0,79,56,6,0.42),oval("#142E44",0,79,37,3,0.68)],motion)
    }
    mutating func leg(_ body:Bone, _ d:Double, _ rear:Bool, _ start:Int) {
        let tag = body.name + (rear ? " · 远腿":" · 近腿")
        var thigh = Bone(name:tag,parentID:body.id,head:.zero,length:40,restAngle:90)
        var shin = Bone(name:tag+" · 小腿",parentID:thigh.id,head:Vec2(40,0),length:37)
        var foot = Bone(name:tag+" · 踝",parentID:shin.id,head:Vec2(37,0),length:12,restAngle:-90)
        ankle[tag] = foot.id
        let side = rear ? 12 : 0
        for f in 0...48 where manualStride {
            let phase = (f+side)%24
            let u = Double(phase%12)/12
            let x = phase<12 ? 24-48*u : -24*cos(u*Double.pi)
            let y = phase<12 ? 69 : 69-14*sin(u*Double.pi)
            let t = Double(f+start)/24
            let rise = body.anim.y.value(at:t)
            let solved = IK.solve(root:Vec2(0,rise),l1:40,l2:37,target:Vec2(d*x,y),bend:-d)
            let roll = phase<12 ? 0 : d*11*sin(u*Double.pi*2)
            thigh.anim.rotation.setKey(time:t,value:solved.a*Angle.rad2deg-90,easing:.linear)
            shin.anim.rotation.setKey(time:t,value:(solved.b-solved.a)*Angle.rad2deg,easing:.linear)
            foot.anim.rotation.setKey(time:t,value:90-solved.b*Angle.rad2deg+roll,easing:.linear)
        }
        p.bones.append(contentsOf:[thigh,shin,foot])
        let z = rear ? 10 : 20, color = rear ? "#173346" : teal
        pane(tag,z,[poly(color,[-11,-4,11,-4,9,36,3,45,-7,42,-11,24],0.43),
                    poly(rear ? dark : "#175459",[-11,3,-5,10,-5,40,-9,39],0.2)],thigh,d)
        pane(tag+" · 裤脚",z+1,[oval(color,0,40,9,8),poly(color,[-9,39,10,39,8,59,5,76,-7,76,-10,52],0.24),
                     box(rear ? indigo : "#72A398",-9,58,16,6)],shin,d)
        pane(tag+" · 鞋",z+2,[poly(shadow,[-9,66,6,67,9,78,20,82,22,87,-9,87],0.23),
                              box(rear ? "#C7895C" : "#F3B96D",-9,84,31,3),
                              box(cream,3,77,7,2)],foot,d)
    }
    mutating func profile(_ d:Double, _ start:Int) throws {
        var body = Bone(name:d>0 ? "右行" : "左行",parentID:motion.id,length:24)
        var scarf = Bone(name:body.name+" · 飘带",parentID:body.id,head:Vec2(0,-53),length:43)
        var arm = Bone(name:body.name+" · 袖",parentID:body.id,head:Vec2(0,-36),length:43)
        for f in 0...48 {
            let t=Double(start+f)/24, u=Double(f)*Double.pi/12
            scarf.anim.rotation.setKey(time:t,value:d*(4.0*sin(u*2-0.55)+2*sin(u*3)),easing:.linear)
            if manualStride {
                body.anim.y.setKey(time:t,value:2.3*cos(2*u),easing:.linear)
                arm.anim.rotation.setKey(time:t,value:d*(22*cos(u)+4),easing:.linear)
            }
        }
        poses[d>0 ? .right : .left] = body.id
        p.bones.append(contentsOf:[body,scarf,arm])
        leg(body,d,true,start); leg(body,d,false,start)
        pane(body.name+" · 风巾",24,[poly("#AD3A37",[0,-59,-26,-55,-53,-57,-86,-46,-71,-45,-70,-39,-49,-47,-18,-44,0,-50],0.34),
            poly("#F36C39",[-1,-56,-27,-65,-50,-67,-79,-77,-74,-67,-83,-65,-50,-56,-20,-53,0,-46],0.38),
            poly("#FFC166",[-15,-60,-42,-65,-73,-73,-69,-67,-45,-62],0.25)],scarf,d)
        pane(body.name+" · 防风外套",26,[
            poly(indigo,[-16,-52,15,-52,25,-24,22,6,10,11,-32,6,-27,-17],0.42),
            poly("#224B5B",[-12,-45,16,-46,22,-22,20,-1,8,4,-23,0,-18,-25],0.4),
            poly("#D5693A",[-16,-47,-26,-24,23,-3,24,-10,-20,-31,-9,-47],0.2),
            poly(ember,[-33,-43,-13,-45,-16,-9,-41,-8,-41,-34],0.42),
            box("#853C35",-40,-27,23,5),box(gold,-31,-27,5,8),box(cream,-36,-36,11,6)],body,d)
        pane(body.name+" · 手套",28,[poly("#234557",[-6,-42,6,-41,8,-15,18,-4,10,5,-6,-6,-11,-28],0.43),
            poly(teal,[-5,-42,4,-42,4,-17,-6,-12,-9,-32],0.48),oval("#172437",15,-1,7,7),
            poly("#FAC467",[-3,-6,6,-14,12,-8,3,-1])],arm,d)
        pane(body.name+" · 头盔",31,[oval(dark,-1,-78,34,35),oval(ember,-2,-81,32,32),
            oval(gold,-3,-83,31,30),poly("#FFE48C",[-27,-98,-7,-111,15,-105,21,-99,-5,-101],0.52),
            poly("#C74F39",[-33,-83,-29,-98,-20,-65,-9,-53,-24,-58],0.3),
            poly(shadow,[-1,-95,26,-96,34,-80,40,-74,30,-64,14,-57,-3,-64,-9,-78],0.5),
            poly("#336179",[1,-88,22,-94,28,-85,12,-87],0.4),oval(ember,-12,-77,12,13),oval(cream,-12,-77,9,10),
            oval("#134455",-12,-77,6,7),box(gold,-14,-80,4,6),
            poly("#F76D37",[-27,-65,-9,-55,24,-59,30,-48,7,-39,-23,-45],0.55),
            poly("#C13D35",[-27,-58,1,-48,24,-50,7,-44,-25,-47],0.36),
            poly(gold,[3,-46,10,-52,17,-46,10,-40]),oval(shadow,10,-46,3,3)],body,d)
        let eye = Bone(name:body.name+" · 睁眼",parentID:body.id,head:Vec2(20*d,-77),length:9)
        let blink = Bone(name:body.name+" · 眨眼",parentID:body.id,head:Vec2(20*d,-77),length:9)
        p.bones += [eye,blink]
        pane(eye.name,33,[oval(signal,18,-78,4.5,7),oval(pearl,19,-81,1.6,2)],eye,d)
        pane(blink.name,33,[box(cream,13,-78,11,2)],blink,d)
        let g = try p.addRigSet(name:body.name+" · 表情",roots:[eye.id,blink.id])
        try p.switchRig(id:g,rootID:blink.id,at:Double(start+21)/24)
        try p.switchRig(id:g,rootID:eye.id,at:Double(start+24)/24)
    }
    mutating func front() {
        let body = Bone(name:"正面待机",parentID:motion.id,length:23)
        poses[.front] = body.id
        p.bones.append(body)
        var art = [oval(ember,0,-78,38,35),oval(gold,0,-81,37,33),oval(dark,0,-76,32,23)]
        for k: Double in [-1,1] {
            art += [oval(signal,14*k,-77,4.5,7),oval(pearl,14*k+1,-80,1.5,2),
                    oval(dark,33*k,-77,6,11),oval(cream,35*k,-77,5,8),
                    box(teal,12*k-9,0,18,70),box(indigo,12*k-9,50,18,10),
                    oval(shadow,14*k,72,13,7),box(cream,14*k-11,76,22,3),
                    oval(shadow,26*k,-20,10,22),oval(gold,26*k,-7,9,7)]
        }
        art += [poly(indigo,[-17,-48,17,-48,28,6,0,10,-28,6],0.45),poly("#F76D37",[-28,-55,0,-50,28,-55,22,-39,0,-34,-22,-39],0.4),
                poly(gold,[0,-43,7,-36,0,-29,-7,-36]),oval(shadow,0,-36,3,3),
                poly(ember,[22,-40,23,-33,-20,-3,-22,-11]),box("#DE6540",-9,-15,26,16),box(gold,3,-11,5,5)]
        pane(body.name,30,art,body)
    }
    mutating func build() throws -> Project {
        p.canvasWidth=640; p.canvasHeight=360; p.fps=24; p.duration=5.5
        p.transparentBackground = false
        for (f,x) in [(0,0),(12,0),(60,192),(72,192),(120,0),(132,0)] {
            motion.anim.x.setKey(time:Double(f)/24,value:Double(x),easing:.linear)
        }
        p.bones = [motion]
        landscape(); front()
        try profile(1,12); try profile(-1,72)
        let g = try p.addRigSet(name:"邮差 · 走向",roots:[poses[.front]!,poses[.right]!,poses[.left]!])
        for (view,id) in poses { try p.setRigFacing(group:g,root:id,facing:view) }
        for start in [12,72] {
            let draft = try RigTravelReview(project:p,group:g,driver:motion.id,first:Double(start)/24,last:Double(start+48)/24,threshold:0.1)
            expect(draft.added.count == 2 && draft.source == p)
            p = draft.result
        }
        let state = try ProjectFile.decode(JSONEncoder().encode(p))
        for (start, d) in [(12,1.0),(72,-1.0)] {
            let prefix = d>0 ? "右行":"左行"
            for f in 0..<48 {
                let pose = Pose(project:state,time:Double(start+f)/24)
                let branch = state.bone(poses[d>0 ? .right:.left])!
                expect(pose.boneWorld[branch.id] != nil)
                let planted = (f/12)%2 == 0 ? " · 近腿" : " · 远腿"
                let foot = state.bone(ankle[prefix+planted])!
                let x = (d>0 ? 216.0 : 408.0) + d*(Double(f/12)*48+24)
                expect(pose.boneHead(foot).distance(to:Vec2(x,289)) < 1e-6,"ground contact")
                expect(abs(pose.boneWorldAngle(foot))<1e-6,"foot angle")
            }
        }
        return state
    }
}

func courierProof(_ out:URL) throws {
    var rig = HarborRun()
    let scene = try rig.build()
    try save(scene,"Harbor-Courier")
    print("PASS Harbor Courier: 96 planted-foot frames + 3 variants + 2 nested expression groups; total assertions", count)
}
