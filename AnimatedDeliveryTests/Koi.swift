import Foundation

/// An editable, transparent, two-tone koi loop. No input files or flattened art.
enum Koi {
    static let width = 384, height = 216, count = 72
    static func illustration() throws -> Project {
        var p=Project(name:"锦 · 游光")
        p.canvasWidth=Double(width); p.canvasHeight=Double(height)
        p.transparentBackground=true
        try p.setFrameRate(numerator:24_000, denominator:1001)
        p.duration=p.frameClock.seconds(count)
        let navy="#15334A", coral="#F14A28", gold="#F4AB38", white="#FFF1D3", teal="#167984"
        func curve(_ color:String,_ points:[Double],_ opacity:Double=1) -> VectorShape {
            precondition((points.count - 2) % 6 == 0)
            var c:[PathCommand]=[.move(Vec2(points[0],points[1]))]
            for i in stride(from:2,to:points.count,by:6) {
                c.append(.cubic(c1:Vec2(points[i],points[i+1]),c2:Vec2(points[i+2],points[i+3]),
                                to:Vec2(points[i+4],points[i+5])))
            }
            c.append(.close)
            return VectorShape(fillHex:color,commands:c,opacity:opacity)
        }
        func dot(_ color:String,_ x:Double,_ y:Double,_ r:Double,_ a:Double=1) -> VectorShape {
            .init(fillHex:color,commands:Shapes.circle(center:Vec2(x,y),r:r),opacity:a)
        }
        func layer(_ title:String, _ shapes:[VectorShape], _ pivot:Vec2, _ angle:Double=0, _ phase:Double=0) {
            let art=VectorArt(shapes:shapes)
            var l=Layer(name:title,kind:.vector,order:p.layers.count,art:art,pivot:pivot,bounds:art.bounds)
            for f in stride(from:0,through:count,by:3) {
                let t=p.frameClock.seconds(f), u=2 * Double.pi * Double(f) / Double(count)
                l.anim.x.setKey(time:t,value:42 * sin(u) + 5 * sin(3*u),easing:.linear)
                l.anim.y.setKey(time:t,value:10 * cos(2*u) + 3 * sin(4*u+phase),easing:.linear)
                l.anim.rotation.setKey(time:t,value:angle * sin(4*u+phase),easing:.linear)
            }
            p.layers.append(l)
        }
        for j in 0..<10 {
            let x=Double([37,72,119,131,345,288,347,227,257,58][j])
            let y=Double([87,193,57,172,89,78,175,196,45,139][j])
            let r=Double([3,4,7,3,5,2,3,6,3,2][j])
            let ring=VectorShape(fillHex:"#00000000",strokeHex:"#51B4B5",strokeWidth:1.5,
                                 commands:Shapes.circle(center:Vec2(x,y),r:r),opacity:0.77)
            let art=VectorArt(shapes:[ring,dot("#ACE5CE",x-r*0.34,y-r*0.42,r*0.23)])
            var l=Layer(name:"浮光 \(j+1)",kind:.vector,order:j,art:art,pivot:Vec2(x,y),bounds:art.bounds)
            for f in stride(from:0,through:count,by:3) {
                let u=(Double(f)/Double(count)+Double(j)*0.149).truncatingRemainder(dividingBy:1)
                let t=p.frameClock.seconds(f)
                l.anim.x.setKey(time:t,value:5*sin(u * .pi * 2),easing:.linear)
                l.anim.y.setKey(time:t,value:-60*u,easing:.linear)
                l.anim.opacity.setKey(time:t,value:sin(u * .pi)*sin(u * .pi),easing:.linear)
            }
            p.layers.append(l)
        }
        var tail=[VectorShape]()
        tail.append(curve(navy,[135,108, 99,106,93,49,30,47, 72,71,35,103,76,109,
                                41,124,68,155,24,172, 99,161,90,117,135,113],0.94))
        tail.append(curve(teal,[126,109, 95,104,91,53,36,49, 72,66,43,110,126,109]))
        tail.append(curve(coral,[124,107, 82,104,98,64,45,55, 84,73,64,105,124,107]))
        tail.append(curve(gold,[117,112, 82,115,73,155,36,168, 87,155,81,139,117,112]))
        tail.append(curve(coral,[125,111, 66,107,66,141,35,168, 83,150,78,118,125,111]))
        tail.append(curve(white,[110,110, 94,102,75,64,52,60, 76,66,82,109,110,110],0.85))
        tail.append(curve(white,[116,111, 88,115,81,142,58,155, 84,140,91,118,116,111],0.85))
        layer("双绫尾",tail,Vec2(126,110),16,1.1)

        let crest=curve(navy,[120,106, 168,95,141,47,120,41, 161,33,209,51,227,84, 206,83,157,109,120,106],0.96)
        let ridge=curve(teal,[135,103, 170,87,153,53,126,42, 158,41,194,63,206,85, 190,91,155,106,135,103])
        let gleam=curve(gold,[140,43, 165,45,192,63,196,86, 186,59,167,49,140,43])
        layer("背鳍",[crest,ridge,gleam],Vec2(189,85),5,2.4)
        var body=[VectorShape]()
        body.append(curve(navy,[112,101, 145,107,171,65,222,69, 270,68,283,86,296,103,
                                 292,107,288,108,295,111, 267,142,202,148,159,125, 141,116,126,115,112,119]))
        body.append(curve(white,[115,103, 147,109,175,69,223,72, 263,69,285,90,292,102,
                                  279,105,289,110,290,111, 254,141,203,144,160,123, 146,116,125,111,115,117]))
        body.append(curve("#FFD090",[125,108, 189,115,238,154,290,110, 269,140,198,144,160,123, 151,118,140,114,125,108]))
        body.append(curve(coral,[115,103, 136,105,142,99,153,96, 128,103,158,104,145,114, 135,113,123,114,115,117]))
        body.append(curve(coral,[151,97, 182,79,197,71,223,72, 219,91,202,77,205,95,
                                  196,113,179,99,175,108, 160,123,171,95,151,97]))
        body.append(curve(coral,[235,72, 263,74,280,88,290,99, 259,93,257,84,250,98, 234,110,242,85,235,72]))
        body.append(curve(navy,[182,124, 218,112,205,105,223,103, 243,100,228,123,242,130,
                                 214,117,209,132,182,124],0.93))
        body.append(curve(gold,[222,76, 245,99,232,121,250,128, 229,119,244,105,222,76]))
        body.append(curve(white,[151,101, 185,84,205,78,223,77, 200,78,188,87,151,101],0.7))
        for row in 0...2 {
            for col in 0..<6 {
                let x=161+Double(col*11+row*5), y=103+Double(row*7)-Double(col)*1.7
                body.append(curve(gold,[x,y, x-5,y+3,x-1,y+11,x+6,y+7, x,y+9,x-2,y+4,x,y],0.73))
            }
        }
        body += [dot(coral,242,109,3),dot(gold,248,115,2),dot(white,264,96,8),
                 dot(navy,264,96,6.3),dot("#060E21",265.5,96,4),dot(white,267,94,1.6)]
        body.append(curve(navy,[292,106, 286,110,284,107,276,106, 284,110,286,111,292,106]))
        body.append(curve(gold,[285,109, 292,121,317,110,320,127, 317,108,295,120,285,109]))
        layer("丹顶锦鲤",body,Vec2(205,105))
        let fin=curve(navy,[231,110, 191,110,209,146,155,155, 202,171,237,141,231,110],0.94)
        let silk=curve(teal,[228,111, 202,120,206,149,162,156, 201,160,222,136,228,111],0.94)
        let rim=curve(gold,[228,110, 207,116,199,149,158,155, 201,152,203,123,228,110])
        let stripe=curve(white,[225,114, 208,131,201,150,179,154, 202,153,211,130,225,114])
        layer("胸鳍",[fin,silk,rim,stripe],Vec2(228,111),12,2.0)
        return p
    }
}
