import Foundation

enum DirectorStage {
    enum Source {
        case drawing([DirectorPart])
        case branch(UUID)
    }
    struct Rig {
        var base:Int
        var joints:[String:Int]
        var scale:Double
        var shadow:Int
    }
    static func vector(_ name:String,_ shapes:[VectorShape],_ order:Int) -> Layer {
        let art = VectorArt(shapes:shapes)
        return Layer(name:name,kind:.vector,order:order,art:art,pivot:art.bounds.center,bounds:art.bounds,bindingMode:.rigid)
    }
    static func scenery(_ setting:String,_ p:inout Project) {
        let night = setting == "月夜山谷", dawn = setting == "晨雾松岭"
        let top = night ? "#0C1838" : dawn ? "#447084" : "#372C4A"
        let sun = night ? "#B7E6FF" : "#FFF2BF"
        let sky = Gradient(stops:[GradientStop(offset:0,hex:top),GradientStop(offset:0.57,hex:night ? "#39708F" : dawn ? "#F3D3A7" : "#FD9D53"),GradientStop(offset:1,hex:"#EDC994")],start:Vec2(0.5,0),end:Vec2(0.5,1))
        let box = Rect(minX:-20,minY:-20,maxX:1940,maxY:1100)
        var back = [VectorShape(fillHex:top,commands:Shapes.rect(box),gradient:sky)]
        for r in [295.0,210,153,124] {
            back.append(VectorShape(fillHex:sun,commands:Shapes.circle(center:Vec2(1190,360),r:r),opacity:r == 124 ? 0.97 : 0.09))
        }
        p.layers.append(vector("天光 · "+setting,back,-600))
        let ridge = DirectorPart("远山",0,0,"""
        6E5866 M-100 630 L144 295 L255 391 L320 334 L566 577 L895 350 L1020 429 L1080 408 L1290 553 L1560 326 L1645 357 L1812 135 L2100 346 L2100 895 L-100 890 Z
        8B7376 M287 388 L321 334 L553 570 L382 471 L375 495 Z M706 500 L895 351 L1021 431 L882 409 Z M1638 369 L1815 136 L1722 361 L1702 314 Z
        E7AE81 M-18 581 Q494 468 899 544 Q530 566 444 612 L101 649 Z M858 581 Q1470 450 2010 504 L1788 599 Z
        264356 M-60 308 L219 448 L304 460 L496 590 L576 563 L1025 709 L1262 593 L1427 580 L1694 419 L1965 280 L2110 942 L-50 962 Z
        486276 M-80 718 Q516 618 946 702 L619 727 L1668 588 L2099 759 L2042 837 L-70 837 Z
        """)
        var far = vector("山岚",ridge.art.shapes,-500)
        far.anim.opacity.setKey(time:0,value:night ? 0.42 : 0.72)
        far.anim.x.setKey(time:0,value:0)
        far.anim.x.setKey(time:p.duration,value:39)
        p.layers.append(far)
        var woods:[VectorShape] = []
        for i in 0..<28 {
            let x = Double(i*79 - 100)
            let h = Double(110+(i*139)%320)
            let y = Double(735+(i*79)%102)
            let w = Double(10+i%3*8)
            var commands:[PathCommand] = []
            for j in 0..<5 {
                let v = Double(j)
                let width = w*(1+v/2)
                let base = y-h+v*h*0.16
                commands += [.move(Vec2(x,base)),.line(Vec2(x+width,base+h*0.36)),.line(Vec2(x,base+h*0.31)),.line(Vec2(x-width,base+h*0.37)),.close]
            }
            woods.append(VectorShape(fillHex:"#102F3B",commands:commands,opacity:0.42+Double(i%4)/8))
        }
        let floor = DirectorPart("山径",0,0,"""
        19323D M-40 699 Q416 782 874 745 L1110 774 L1970 651 L1970 1110 L-40 1110 Z
        71564A M-40 865 L360 803 L1270 794 L1650 762 L1970 806 L1180 836 L1710 848 L1988 946 L-40 1021 Z
        B47747 M220 874 L973 810 L1290 810 L870 852 L1597 865 L1150 898 L1580 933 L82 954 L641 902 Z
        DFAC6B M382 882 L1243 858 L1090 877 L1323 878 L904 892 Z M696 939 L944 912 L1344 913 Z
        273138 M-35 884 L615 941 L418 944 L1230 981 L1980 897 L1980 1114 L-40 1114 Z
        """)
        woods += floor.art.shapes
        p.layers.append(vector("松林 · 山径",woods,-410))
        if !dawn {
            var bamboo:[VectorShape] = []
            for i in 0..<9 {
                let side = i%2 == 0 ? 1.0 : -1.0
                let x = side == 1 ? Double(i*39) : 1920-Double(i*35)
                let w = 44.0-Double(i)*4
                let tilt = side*Double(80-i*24)
                for j in 0..<6 {
                    let a = Vec2(x+tilt*Double(j)/6,900-Double(j*183))
                    let b = a+Vec2(tilt/6,-180)
                    let edge = Vec2(w,0)
                    let path:[PathCommand] = [.move(a),.line(b),.line(b+edge),.line(a+edge),.close]
                    bamboo.append(VectorShape(fillHex:"#0B222D",commands:path,opacity:1-Double(i)*0.072))
                    if j >= 3 {
                        let tip = a+Vec2(side*158,67)
                        let leaf:[PathCommand] = [.move(a),.quad(control:a+Vec2(side*120,-18),to:tip),.quad(control:a+Vec2(side*105,22),to:a),.close]
                        bamboo.append(VectorShape(fillHex:"#123443",commands:leaf))
                    }
                }
            }
            p.layers.append(vector("风竹",bamboo,-385))
        }
        for i in 0..<11 {
            let v = Double(i)
            let part = DirectorPart("叶",0,0,"D78C39 M-24 8 Q-2 -17 27 -9 Q3 9 -24 8 Z")
            var leaf = vector("风中落叶 \(i+1)",part.art.shapes,300+i)
            for j in 0...12 {
                let u = Double(j)/12, time = u*p.duration
                leaf.anim.x.setKey(time:time,value:190*v+130*sin(u*11+v)-310*u,easing:.linear)
                leaf.anim.y.setKey(time:time,value:-260+66*v+930*u+47*sin(u*16+v),easing:.linear)
                leaf.anim.rotation.setKey(time:time,value:540*u+v*67,easing:.linear)
                leaf.anim.scaleY.setKey(time:time,value:0.62+0.36*cos(u*24+v))
            }
            p.layers.append(leaf)
        }
    }

    static func install(_ source:Source, name:String, index:Int, original:Project, into p:inout Project) throws -> Rig {
        let shadow = p.layers.count
        let shape = VectorShape(fillHex:"#1B1E27",commands:Shapes.ellipse(center:.zero,rx:212,ry:22),opacity:0.52)
        p.layers.append(vector("投影 · "+name,[shape],-300+index))
        switch source {
        case .drawing(let parts):
            let bounds = VectorArt(shapes:parts.flatMap { $0.art.shapes }).bounds
            guard !bounds.isEmpty,parts.allSatisfy({ !$0.art.isEmpty }) else { throw DirectionFailure("角色缺少有效轮廓。") }
            let root = p.layers.count
            let order = 30+index*50
            let group = Layer(name:name,kind:.group,order:order,pivot:.zero,bounds:bounds,tags:["animuse:branch-transform",LinkedScene.stackTag])
            p.layers.append(group)
            var joints:[String:Int] = [:]
            for part in parts {
                var layer = vector(name+" · "+part.joint,part.art.shapes,order+1+joints.count)
                layer.parentID = group.id
                layer.pivot = part.pivot
                joints[part.joint] = p.layers.count
                p.layers[root].childIDs.append(layer.id)
                p.layers.append(layer)
            }
            return Rig(base:root,joints:joints,scale:1,shadow:shadow)
        case .branch(let id):
            let count = p.layers.count
            let transfer = try LayerTransfer(id,from:original)
            let root = try transfer.paste(into:&p,as:name)
            guard let i = p.layers.firstIndex(where:{$0.id == root}) else { throw LayerTransfer.Problem.invalid }
            let pose = Pose(project:p,time:0)
            var points:[Vec2] = []
            for layer in p.layers.dropFirst(count) where layer.isRenderable && pose.isVisible(layer) {
                let b = layer.bounds
                guard let m = pose.layerTransform[layer.id] else { continue }
                for x in [b.minX,b.maxX] { for y in [b.minY,b.maxY] {
                    points.append(m.apply(Vec2(x,y)))
                }}
            }
            let box = Rect.bounding(points:points)
            guard !box.isEmpty else { throw DirectionFailure("所选素材在首帧不可见。请选择有内容的顶层组。") }
            let shift = Vec2(p.layers[i].anim.x.value(at:0),p.layers[i].anim.y.value(at:0))
            p.layers[i].order = 30+index*50
            p.layers[i].pivot = Vec2(box.center.x,box.maxY)-shift
            p.layers[i].anim = LayerAnimation()
            return Rig(base:i,joints:[:],scale:min(510/box.height,580/box.width),shadow:shadow)
        }
    }

    static func act(_ rig:Rig,_ action:String,_ actor:Int,_ x:Double,_ u:Double,_ t:Double,_ p:inout Project) {
        let side = actor == 0 ? 1.0 : -1.0
        let pulse = sin(Double.pi*u)
        let cycle = sin(u*4*Double.pi)
        let prep = max(0,1-abs(u-0.18)/0.18)
        let hit = max(0,1-abs(u-0.58)/0.32)
        let run = action == "前行" || action == "退场"
        let leap = action == "扑跃"
        let evade = action == "闪避"
        let strike = action == "反击"
        let crouch = action == "蓄力" ? pulse : (leap || strike ? prep : 0)
        let jump = leap ? 176*pow(sin(Double.pi*max(0,(u-0.18)/0.82)),2) : evade ? 65*pulse : 0
        let lean = (evade ? -13*pulse : strike ? 16*hit : 0)+8*crouch
        let ground = 869.0 + Double(actor)*11
        let pivot = p.layers[rig.base].pivot
        let bob = run ? -15*abs(cycle) : -3*pulse
        let px = x*19.2 + side*(strike ? 83*hit : 0)
        let sy = rig.scale*(1-0.16*crouch-0.06*hit*(evade ? 1 : 0))
        var a = p.layers[rig.base].anim
        a.x.setKey(time:t,value:px-pivot.x,easing:.linear)
        a.y.setKey(time:t,value:ground-pivot.y-jump+bob,easing:.linear)
        a.rotation.setKey(time:t,value:side*lean,easing:.linear)
        a.scaleX.setKey(time:t,value:rig.scale*(1+0.05*crouch),easing:.linear)
        a.scaleY.setKey(time:t,value:sy,easing:.linear)
        p.layers[rig.base].anim = a
        p.layers[rig.shadow].anim.x.setKey(time:t,value:px,easing:.linear)
        p.layers[rig.shadow].anim.y.setKey(time:t,value:ground)
        p.layers[rig.shadow].anim.scaleX.setKey(time:t,value:1-jump/430)
        p.layers[rig.shadow].anim.opacity.setKey(time:t,value:1-jump/250)
        for (label,i) in rig.joints {
            let rotation:Double
            switch label {
            case "头": rotation = side*((action == "回望" ? -14 : -3)*pulse-lean*0.6)
            case "尾","飘带","衣带": rotation = (label == "尾" ? 19 : 10)*sin(t*5+u)+13*hit
            case "近臂": rotation = side*(run ? 21*cycle : strike ? -89*hit : leap ? -41*hit : 9*pulse)
            case "远臂": rotation = side*(run ? -20*cycle : leap ? -25*hit : 15*pulse)
            case "近腿": rotation = run ? -16*cycle : leap ? -30*hit : 0
            case "远腿": rotation = run ? 16*cycle : leap ? -17*hit : 0
            default: continue
            }
            p.layers[i].anim.rotation.setKey(time:t,value:rotation,easing:.linear)
        }
    }

    static func compile(_ board:DirectorBoard,brief:String,seconds:Int,sources:[Source],original:Project) throws -> Project {
        _ = try board.checked(brief:brief)
        guard (6...30).contains(seconds),sources.count == board.cast.count else { throw DirectionFailure("请确认片长和所有角色素材。") }
        var p = Project(name:board.title)
        p.canvasWidth = 1920
        p.canvasHeight = 1080
        p.fps = 24
        p.duration = Double(seconds)
        p.backgroundHex = "#192536"
        p.transparentBackground = false
        p.loop = false
        p.camera.useTrackCenter = true
        p.markers = []
        scenery(board.setting,&p)
        var rigs:[Rig] = []
        for i in sources.indices {
            try Task.checkCancellation()
            rigs.append(try install(sources[i],name:board.cast[i].name,index:i,original:original,into:&p))
        }
        var from = rigs.count == 1 ? [34] : rigs.count == 2 ? [19,84] : [16,50,84]
        let cuts = board.cuts(seconds)
        for (k,shot) in board.shots.enumerated() {
            try Task.checkCancellation()
            let cut = cuts[k]
            p.markers?.append(Marker(time:Double(cut.lowerBound)/24,name:"\(k+1) · \(shot.beat)",colorHex:"#FAB956"))
            let steps = min(cut.count-1,24)
            for j in 0...steps {
                let frame = cut.lowerBound + (cut.count-1)*j/steps
                let t = Double(frame)/24
                let u = Double(j)/Double(steps)
                let eased = u*u*(3-2*u)
                var positions:[Double] = []
                for i in rigs.indices {
                    let x = Double(from[i])+Double(shot.end[i]-from[i])*eased
                    positions.append(x)
                    act(rigs[i],shot.moves[i],i,x,u,t,&p)
                }
                let middle = (positions[0]+positions[positions.count-1])*9.6
                var z = 1.0, cx = 960.0, cy = 540.0
                switch shot.lens {
                case "主角","对手":
                    let who = shot.lens == "主角" ? 0 : rigs.count-1
                    z = 1.83+0.18*eased
                    cx = positions[who]*19.2+(who == 0 ? 90 : -90)
                    cy = who == 0 ? 505 : 625
                case "推进": z = 1+0.19*eased; cx = middle
                case "拉远": z = 1.33-0.33*eased; cx = middle
                case "双人": z = 1.25+0.11*sin(u*Double.pi); cx = middle; cy = 560
                default: break
                }
                let x = min(1920-960/z,max(960/z,cx))
                p.camera.x.setKey(time:t,value:x,easing:.linear)
                p.camera.y.setKey(time:t,value:min(1080-540/z,max(540/z,cy)),easing:.linear)
                p.camera.zoom.setKey(time:t,value:z,easing:.linear)
            }
            from = shot.end
        }
        try ProjectFile.validate(p)
        return p
    }
}
