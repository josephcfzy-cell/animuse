import Foundation

extension CinemaLighting {
    /// The same sun, headland and lighthouse hold across changes of lens. All
    /// movement is in scene time, not shot time: a cut never resets the ferry.
    struct Harbor {
        let span: ClosedRange<Double>
        let beacon = Vec2(1320, 302)
        let sea = 530.0
        let ink = "#162339"
        let warm = "#FFECAE"
        let gate = Rect(minX: -2, minY: -2, maxX: 1922, maxY: 1082)

        init?(places: [String], index: Int, policy: String?, marks: [Marker], end: Double) {
            guard places.indices.contains(index), places[index] == "lighthouse_bay", marks.count == places.count else { return nil }
            var a = index, b = index
            if policy != "independent" {
                while a > 0 && places[a - 1] == places[index] { a -= 1 }
                while b + 1 < places.count && places[b + 1] == places[index] { b += 1 }
            }
            span = marks[a].time...(b + 1 < marks.count ? marks[b + 1].time : end)
        }

        func skyline(_ p: inout Plate) {
            p.gradient(gate, [(0,"#172244"), (0.19,"#556491"), (0.34,"#CE8281"),
                              (0.43,"#FFA26F"), (0.50,"#FFDF9E"), (1,"#0C233B")])
            p.wash(0.15, 0.30, 0.53, "#4DA0B9", 0.44)
            p.wash(0.57, 0.44, 0.36, "#FFB34A", 0.63)
            var rng = SeededRandom(seed: 314159)
            var stars: [PathCommand] = []
            for _ in 0..<86 {
                let x = rng.range(0, 1920), y = rng.range(0, 244), r = rng.range(0.5, 1.7)
                stars += Shapes.polygon([Vec2(x-r,y), Vec2(x,y-r), Vec2(x+r,y), Vec2(x,y+r)])
            }
            p.paint(stars,"#FFF5D5",0.71)
            p.glow(1075,447,480,312,"#FFC555",0.91)
            p.glow(1075,447,244,213,"#FFF0AC",0.85)
            p.paint(Shapes.circle(center:Vec2(1075,447), r:88), "#FFFFDB", 1,
                    ramp([(0,"#FFFFFF"),(0.7,"#FFF2BA"),(1,"#FFB566")]))
            // Broad windswept cloud silhouettes split into warm and cool ribbons.
            for n in 0..<35 {
                let x = rng.range(38,1880), y = rng.range(24,471)
                let w = min(rng.range(85,473), x+1, 1921-x)
                let h = rng.range(2,26) * (1.30 - y/500)
                let path: [PathCommand] = [
                    .move(Vec2(x-w,y+0.05*w)), .quad(control:Vec2(x-w*0.57,y+0.02*w-h*0.73),to:Vec2(x-w*0.36,y-h*0.35)),
                    .cubic(c1:Vec2(x-w*0.24,y-h*1.20),c2:Vec2(x-w*0.12,y-h*1.21),to:Vec2(x+w*0.12,y-h*0.8)),
                    .quad(control:Vec2(x+w*0.33,y-h*1.3),to:Vec2(x+w*0.46,y-h)), .line(Vec2(x+w,y-h*1.6-0.018*w)),
                    .quad(control:Vec2(x+w*0.18,y+h*0.34),to:Vec2(x-w,y+0.05*w)), .close]
                let tint = y > 330 ? "#C55C70" : "#2C325B"
                p.paint(path,tint,n%3 == 0 ? 0.61 : 0.32,
                        ramp([(0,tint+"20"),(0.57,tint),(0.92,"#ED9878"),(1,"#FFEAB4")]))
                if n.isMultiple(of: 3) { p.glow(x,y+h*0.15,w*0.72,h*0.17+1,warm,0.6) }
            }
            for (x,y,w) in [(1012.0,440.0,312.0),(1102,462,244),(997,478,132),(1112,490,160)] {
                p.glow(x,y,w,5,"#FFB478",0.79)
            }
            // Successive capes lose contrast through the marine layer.
            for j in 0..<3 {
                var coast = [Vec2(-2,sea+4)]
                for i in 0...96 {
                    let x = Double(i)*20
                    let shoulder = pow(min(1,abs(x-1075)/920),1.7)
                    let ripple = 1 + 0.12*sin(x/100 + Double(j)*3) + 0.08*cos(x/36) + rng.range(-0.035,0.035)
                    let y = sea + 7 - (188-Double(j)*43)*shoulder*ripple - 15*sin(x/171)
                    coast.append(Vec2(x,y))
                }
                coast.append(Vec2(1922,sea+7))
                let color = ["#975F78","#565477","#2A405E"][j]
                p.paint(Shapes.polygon(coast),color,0.87,ramp([(0,color),(1,"#D98977")]))
            }
            p.gradient(Rect(minX:-2,minY:sea,maxX:1922,maxY:1082),
                       [(0,"#FCAB73"), (0.06,"#C27773"), (0.19,"#68708B"), (0.48,"#2F536F"), (1,"#071732")])
            p.glow(1064,578,496,57,"#FFC46E",0.78)
            p.glow(1077,740,118,259,"#FF9E63",0.32)
            p.glow(399,691,371,134,"#258A93",0.50)
            p.glow(1730,668,330,146,"#09516A",0.60)
            // A reflection widens and breaks into longer facets with distance
            // from the horizon. One batched vector path per hue, not 800 layers.
            var fragments = [[PathCommand]](repeating: [], count: 6)
            for i in 0..<950 {
                let d = pow(rng.next(),1.77)
                let y = sea+3+d*334
                let lit = i%3 == 1
                let x = lit ? 1075+rng.range(-1,1)*(59+d*235) : rng.range(4,1916)
                let w = min(x,1920-x,rng.range(4,32)*(0.67+d*1.95))
                let h = 0.65+d*rng.range(0.45,3.1)
                let c = lit ? (i%2 == 0 ? 4 : 5) : i%4
                fragments[c] += Shapes.polygon([Vec2(x-w,y),Vec2(x+w*0.32,y-h),Vec2(x+w,y),Vec2(x-w*0.44,y+h*0.50)])
            }
            let palette = ["#092D4A","#4BA4A4","#FBBE9C","#17284D","#FFF6AF","#FF9C59"]
            let alpha = [0.41,0.35,0.6,0.40,0.85,0.89]
            for i in fragments.indices { p.paint(fragments[i], palette[i], alpha[i]) }
            p.glow(49,564,558,59,"#FFBB96",0.42)
            headland(&p)
            p.glow(1302,595,400,38,"#F9AD8A",0.47)
        }

        private func headland(_ p: inout Plate) {
            let coast = [Vec2(1083,563),Vec2(1152,539),Vec2(1194,533),Vec2(1237,489),
                         Vec2(1320,471),Vec2(1371,477),Vec2(1448,453),Vec2(1535,485),Vec2(1620,472),
                         Vec2(1750,528),Vec2(1842,542),Vec2(1923,540),Vec2(1923,568)]
            p.paint(Shapes.polygon(coast),"#192742",1,
                    ramp([(0,"#764852"),(0.52,"#293454"),(1,"#162B42")]))
            var rng = SeededRandom(seed: 148)
            // Weathered bluff stays above the waterline. Fine strata and
            // reflected lanterns soften the change of medium without fake mirrors.
            var detail = [[PathCommand]](repeating:[],count:4)
            for i in 0..<142 {
                let x = rng.range(1208,1898)
                let peak = max(0,1-abs(x-1420)/437)
                let y = 561-rng.range(5,95)*peak
                let w = rng.range(4,35)
                let h = min(563-y,rng.range(5,37))
                detail[i%4] += Shapes.polygon([Vec2(x-w,y+h),Vec2(x-w*0.75,y+h*0.68),Vec2(x-w*0.44,y+1),
                                  Vec2(x+w*0.1,y),Vec2(x+w*0.24,y+h*0.12),Vec2(x+w,y+h*0.73),Vec2(x+w,y+h)])
            }
            for (i,c) in ["#C17262","#502F4B","#203452","#131F39"].enumerated() {
                p.paint(detail[i],c,i==0 ? 0.28 : 0.65)
            }
            for i in 0..<25 {
                let x = rng.range(1196,1816)
                let w = rng.range(6,49), y = rng.range(561,578)
                p.stroke(Shapes.line(Vec2(x-w,y),Vec2(x+w,y)),i%3 == 0 ? "#DC9C7C" : "#303252",rng.range(1,5),0.74)
            }
            var copse = [PathCommand]()
            for _ in 0..<56 {
                let x = rng.range(1388,1855), y = 480+(x-1410)*0.152
                let r = rng.range(5,17), h = rng.range(16,85)*(1-abs(x-1530)/460)
                copse += Shapes.polygon([Vec2(x-r,y),Vec2(x-r*0.33,y-h*0.32),Vec2(x-r*0.76,y-h*0.28),
                        Vec2(x-r*0.21,y-h*0.60),Vec2(x-r*0.43,y-h*0.59),Vec2(x+2,y-h),Vec2(x+r*0.66,y-h*0.56),
                        Vec2(x+r*0.34,y-h*0.60),Vec2(x+r,y-h*0.26),Vec2(x+r*0.47,y-h*0.31),Vec2(x+r,y)])
            }
            p.paint(copse,"#242B41",0.85)
            for i in 0..<13 {
                let x = 1386+Double(i)*28
                let y = 468+Double(i)*3.8 + rng.range(-12,9)
                let h = rng.range(18,42)
                p.rectangle(x,y,36,h,"#253448")
                p.paint(Shapes.polygon([Vec2(x-5,y+1),Vec2(x+14,y-14),Vec2(x+39,y+1)]),"#592B39")
                p.rectangle(x+2,y-1,10,h,"#97504D")
                for j in 0..<3 {
                    let c = x+5+Double(j)*10
                    p.rectangle(c,y+6,4,6,warm,0.89)
                    if j == 1 { p.glow(c,y+9,21,15,"#FFB542",0.39) }
                }
            }
            for i in 0..<31 {
                let x = 1215+Double(i)*18
                let y = 531 - 14*sin(Double(i)*0.36) + Double(i)*0.69
                p.rectangle(x-0.8,y-4,1.6,9,ink)
                p.paint(Shapes.circle(center:Vec2(x,y-4),r:1.65),"#FFEE9D")
                p.glow(x,y-4,12,11,"#FFAC50",0.79)
                if i%4 == 1 {
                    p.glow(x,594,12,40,"#FFE3A4",0.55)
                    for j in 0..<10 {
                        let sy = 572+Double(j)*4
                        p.rectangle(x-rng.range(4,14),sy,rng.range(7,18),1.8,"#FFE693",0.71)
                    }
                }
            }
            let x = beacon.x, y = beacon.y
            // Battered chalk masonry and vermilion keeper's bands.
            func band(_ top: Double, _ bottom: Double, _ color: String, _ stops: Stops) {
                let a = 21+0.071*top, b = 21+0.071*bottom
                p.paint(Shapes.polygon([Vec2(x-a,y+top),Vec2(x+a,y+top),Vec2(x+b,y+bottom),Vec2(x-b,y+bottom)]),
                        color, 1, ramp(stops, from:Vec2(0,0.5), to:Vec2(1,0.5)))
            }
            band(22,188,"#FBE8B9",[(0,"#FFFFC8"),(0.18,"#FFE6A1"),(0.42,"#D99779"),(0.48,"#66566C"),(1,"#302E48")])
            for start in [47.0,111] {
                band(start,start+29,"#BB4E52",[(0,"#FF9563"),(0.34,"#C74542"),(0.49,"#682F46"),(1,"#391D36")])
            }
            for top in [34.0,82,144] {
                p.rectangle(x-6,y+top,9,16,ink)
                p.rectangle(x-5,y+top,4,12,warm)
                p.glow(x-4,y+top+8,16,22,"#FFAD50",0.67)
            }
            p.rectangle(x-31,y+187,68,5,ink)
            p.rectangle(x-29,y+18,58,8,ink)
            p.rectangle(x-37,y+13,74,6,ink)
            for i in -4...4 { p.rectangle(x+Double(i)*9,y-1,1.5,16,ink) }
            p.rectangle(x-37,y-1,74,2,ink)
            p.rectangle(x-18,y-17,36,32,ink)
            p.rectangle(x-15,y-14,30,23,"#E57F47")
            p.rectangle(x-4,y-14,8,23,"#FFF2AC")
            for i in -1...1 { p.rectangle(x+Double(i)*10-1,y-15,1.8,28,ink) }
            p.paint(Shapes.polygon([Vec2(x-25,y-17),Vec2(x-6,y-35),Vec2(x+6,y-35),Vec2(x+25,y-17)]),ink)
            p.rectangle(x-1,y-66,2,36,ink)
            p.paint(Shapes.circle(center:Vec2(x,y-37),r:4),ink)
            p.paint(Shapes.circle(center:Vec2(x,y-66),r:2.6),"#FFFBD0")
            p.glow(x,y-66,14,14,"#FF743A",0.74)
            p.glow(x,y,42,42,"#FFC754",0.45)
        }

        /// Each moving element has its own normal vector art and transform keys.
        enum Part: String, CaseIterable {
            case signal, ripples, gulls, ferry
            var label: String {
                switch self {
                case .signal: return "灯塔光束"
                case .ripples: return "潮汐碎光"
                case .gulls: return "鸥群"
                case .ferry: return "归船"
                }
            }
            var resolution: Double {
                switch self {
                case .signal, .ripples: return 0.42
                case .gulls, .ferry: return 1
                }
            }
        }

        func motion(_ part: Part, time: Double) -> (x: Double, y: Double, opacity: Double) {
            let t = time - span.lowerBound
            let u = max(0, min(1,t/(span.upperBound-span.lowerBound)))
            switch part {
            case .ferry:
                // Full run from offscreen to the right-hand third. Decelerate
                // at the harbour mouth. No dependence on the number of shots.
                let v = max(0, min(1, (u-0.08)/0.92))
                let x = 978 * pow(1-v, 1.64)
                return (x, 2.3*sin(t*2.81)+1.6*cos(t*1.47), 1)
            case .gulls:
                return (-59*t, 10*sin(t*0.83) - 2*t, 1)
            case .ripples:
                return (9*sin(t*1.83),2*cos(t*2.3),0.57+0.27*sin(t*2.24))
            case .signal:
                let phase = (t+0.51).truncatingRemainder(dividingBy: 5.6)
                let a = exp(-pow((phase-1.55)/0.33,2)), b = exp(-pow((phase-2.35)/0.28,2))
                return (0,0,0.055+0.91*a+0.78*b)
            }
        }

        func art(_ part: Part) -> Plate {
            var p = Plate()
            switch part {
            case .signal:
                let b = beacon
                let fan = [Vec2(b.x,b.y-5),Vec2(21,132),Vec2(20,395),Vec2(b.x,b.y+5)]
                p.paint(Shapes.polygon(fan),"#FFF9CE",0.62,
                        ramp([(0,"#FFE88700"),(0.62,"#FFEF9E61"),(1,"#FFF9CB")],from:Vec2(0,0.5),to:Vec2(1,0.5)))
                p.glow(b.x,b.y,254,251,"#FFB24D",0.71)
                p.glow(b.x,b.y,175,17,"#FFFDCE",0.98)
                p.glow(b.x,b.y,43,43,"#FFFFE1",1)
                p.paint(Shapes.circle(center:b,r:7.5),"#FFFFFF")
            case .ripples:
                var rng = SeededRandom(seed: 964), flecks = [PathCommand]()
                for i in 0..<177 {
                    let x = i%2 == 1 ? 1070+rng.range(-110,127) : rng.range(8,1900)
                    let y = rng.range(574,812)
                    let w = rng.range(4,33)
                    flecks += Shapes.polygon([Vec2(x-w,y),Vec2(x,y-1.7),Vec2(x+w,y),Vec2(x,y+1.6)])
                }
                p.paint(flecks,"#FFFBDD",0.8)
                for (x,y) in [(945.0,777.0),(1198,711),(1101,640),(1357,593),(801,692)] {
                    p.glow(x,y,33,37,"#FFE481",0.68)
                    p.glow(x,y,39,4,"#FFF5D7",1)
                }
            case .gulls:
                for (x,y,s) in [(989.0,247.0,0.79),(1094,207,0.56),(1160,256,0.54),(1283,221,0.35),(1179,157,0.40)] {
                    let wing: [PathCommand] = [.move(Vec2(-48,-9)),.quad(control:Vec2(-22,-14),to:Vec2(0,6)),
                            .quad(control:Vec2(21,-17),to:Vec2(48,-25)),.quad(control:Vec2(20,-10),to:Vec2(8,10)),
                            .line(Vec2(11,15)),.line(Vec2(-8,13)),.quad(control:Vec2(-21,-3),to:Vec2(-48,-9)),.close]
                    p.paint(VectorArt.transformed(wing,by:.translation(Vec2(x,y)) * .scale(s,s)),"#202844",0.91)
                }
            case .ferry: ferry(&p)
            }
            return p
        }

        private func ferry(_ p: inout Plate) {
            let x = 1210.0, y = 679.0
            let hull = "#142639"
            p.glow(x+23,y+18,183,32,"#082039",0.89)
            p.glow(x+116,y+1,197,12,"#FDF0CD",0.97)
            var foam = [PathCommand]()
            var seaRng = SeededRandom(seed: 552)
            for j in 0..<86 {
                let u = Double(j)/85
                let sx = x+88+u*225, sy = y+seaRng.range(-8,12)*u
                foam += Shapes.polygon([Vec2(sx-7,sy), Vec2(sx,sy-seaRng.range(0.7,2.6)), Vec2(sx+12,sy)])
            }
            p.paint(foam,"#FBECCD",0.73)
            for i in 0..<7 {
                let a = Double(i)
                p.stroke(Shapes.line(Vec2(x-115+12*a,y+4*a),Vec2(x+157-7*a,y+4*a)),i%3==0 ? "#FFE69A" : "#183346",1.8,0.74)
            }
            p.paint(Shapes.polygon([Vec2(x-133,y-49),Vec2(x+121,y-38),Vec2(x+107,y),Vec2(x-91,y)]),hull,1,
                    ramp([(0,"#263F57"),(0.69,"#122640"),(0.74,"#BB4540"),(1,"#8C303C")]))
            p.stroke(Shapes.line(Vec2(x-133,y-49),Vec2(x+121,y-38)),warm,3)
            p.rectangle(x-82,y-78,172,31,"#D48F6F")
            p.rectangle(x-82,y-74,172,23,"#FFE9BA")
            p.rectangle(x-83,y-79,174,5,hull)
            p.rectangle(x-84,y-48,178,4,hull)
            for i in 0..<12 {
                let wx = x-75+Double(i)*13.6
                p.rectangle(wx,y-72,10,16,hull)
                p.rectangle(wx+1,y-69,7.8,10,i%4==1 ? "#FFCE61" : "#84B7BE")
                if i%4 == 1 {
                    p.glow(wx+3,y-66,21,21,"#FFC84F",0.54)
                    p.glow(wx+4,y+29,11,55,"#FFA96B",0.44)
                }
            }
            p.rectangle(x-64,y-99,58,21,"#FFCE90")
            p.rectangle(x-69,y-102,65,4,hull)
            for i in 0..<4 { p.rectangle(x-62+Double(i)*13.3,y-96,10,10,hull) }
            p.rectangle(x+17,y-109,25,31,"#A53732")
            p.rectangle(x+17,y-110,25,9,hull)
            p.rectangle(x+49,y-100,20,25,hull)
            p.rectangle(x-25,y-145,2.7,44,hull)
            p.rectangle(x-39,y-133,28,2,hull)
            p.paint(Shapes.polygon([Vec2(x-22,y-143),Vec2(x+6,y-135),Vec2(x-22,y-130)]),"#FF5644")
            for end in [Vec2(x-119,y-49),Vec2(x+78,y-75)] { p.stroke(Shapes.line(Vec2(x-23,y-135),end),hull,1.15) }
            for i in 0..<3 {
                let x0 = x+Double(i)*39-4
                p.paint(Shapes.circle(center: Vec2(x0,y-34),r:7),hull,0.89)
                p.stroke(Shapes.circle(center: Vec2(x0,y-34),r:5.5),"#FB8256",2.5)
                p.rectangle(x0-1,y-48,2,9,"#694445")
            }
            for i in 0..<6 {
                let pt = Vec2(x-74+Double(i)*30,y-22)
                p.paint(Shapes.circle(center:pt,r:3.7),warm)
            }
            p.glow(x-22,y-146,25,25,"#FF7C49",0.87)
            p.paint(Shapes.circle(center:Vec2(x-22,y-146),r:3.5),"#FFFAE1")
            p.glow(x-108,y-53,37,34,"#FFD985",0.93)
            p.glow(x-108,y-53,83,5,"#FFFCD8",0.99)
            p.paint(Shapes.circle(center:Vec2(x-108,y-53),r:4),"#FFFCEC")
            var rng = SeededRandom(seed: 4527)
            for i in 0..<26 {
                let u = Double(i)/25
                p.glow(x+30+u*220,y-115-32*sqrt(u)+rng.range(-5,5),16+28*u,10+11*u,"#565368",0.41*(1-u))
            }
        }

        /// Defocused sea oats and pin lights stay outside the central performance
        /// area. The near plane moves against, rather than with, the far headland.
        func reeds(_ p: inout Plate) {
            var rng = SeededRandom(seed: 4183)
            for side in [-1.0,1.0] {
                let corner = side < 0 ? 0.0 : 1920.0
                let hue = side < 0 ? "#448194" : "#FFB76A"
                p.glow(corner-side*76,1028,206,254,"#091726",0.67)
                for i in 0..<32 {
                    let x = corner-side*rng.range(32,227)
                    let y = rng.range(733,1055) + (abs(x-corner)-110)*0.57
                    let tip = Vec2(x-side*rng.range(-54,48),y)
                    let base = Vec2(x,1085)
                    let stalk: [PathCommand] = [.move(base),.quad(control:Vec2(x+side*5,y+69),to:tip),
                             .quad(control:Vec2(x+side*13,y+67),to:Vec2(x+side*10,1086)),.close]
                    p.paint(stalk,i%4 == 1 ? hue : "#07172A",i%4 == 1 ? 0.38 : 0.65)
                    if i%3==0 {
                        let blade = Shapes.capsule(from:tip,to:tip+Vec2(-side*12,-36),width:rng.range(3,11))
                        p.paint(blade, i%2 == 1 ? hue : "#171C2C",0.62)
                    }
                }
                for _ in 0..<15 {
                    let x = corner-side*rng.range(42,208), y = rng.range(660,1070)
                    let r = rng.range(6,36)
                    p.glow(x,y,r*1.4,r*1.4,hue,0.28)
                    p.paint(Shapes.circle(center:Vec2(x,y),r:r),hue,0.24,
                         ramp([(0,hue+"4A"),(0.69,hue+"92"),(0.82,hue+"BA"),(1,hue+"00")],
                              from:Vec2(0.5,0.5),radius:0.5))
                }
            }
        }

        /// A fixed-size, actor-space floor keeps the shoe contacts independent
        /// from the distant water's parallax. The strips extend beyond a pan.
        func pier(_ p: inout Plate) {
            let top = 844.0
            p.gradient(Rect(minX:-340,minY:top,maxX:2260,maxY:1083),
                       [(0,"#DFA16C"),(0.05,"#895653"),(0.40,"#5B4052"),(1,"#211F36")])
            p.glow(1070,873,516,198,"#FFC876",0.47)
            p.rectangle(-340,top,2600,6,"#FEE3A5")
            var rng = SeededRandom(seed: 351)
            for i in -7...7 {
                let x0 = 960+Double(i)*171
                let x1 = 960+Double(i)*234
                p.stroke(Shapes.line(Vec2(x0,850),Vec2(x1,1083)),ink,4,0.93)
                p.stroke(Shapes.line(Vec2(x0+4,850),Vec2(x1+4,1083)),"#FFC076",2,0.59)
                for row in [864.0, 991, 1032] {
                    let u = (row-850)/233
                    let x = x0+u*(x1-x0)+15
                    p.paint(Shapes.ellipse(center:Vec2(x,row),rx:4,ry:2.5),ink,0.89)
                }
            }
            for i in 0..<149 {
                let x = rng.range(-269,2176), y = rng.range(857,1085)
                p.stroke(Shapes.line(Vec2(x,y),Vec2(x+(x-960)*0.00082*rng.range(10,65),y+rng.range(8,33))),
                         i%3 == 0 ? "#FFAD6D" : "#271C34",rng.range(1.15,4.1),0.25)
            }
            for x in [-180.0,220,620,1020,1420,1820,2220] {
                let y = 766.0
                let next = x+400
                if x < 2200 {
                    let rope: [PathCommand] = [.move(Vec2(x,y)),.quad(control:Vec2(x+200,y+104),to:Vec2(next,y))]
                    p.stroke(rope,ink,10)
                    p.stroke(rope,"#F8AE6D",2.4,0.83)
                }
                p.rectangle(x-19,y-28,38,111,ink)
                p.rectangle(x-18,y-26,6,103,"#A0675A")
                p.rectangle(x-21,y-24,42,8,"#341F32")
                p.paint(Shapes.ellipse(center:Vec2(x,y-26),rx:21,ry:5),"#FFCA90")
                for k in 0...3 { p.rectangle(x-22,y-2+Double(k)*5,44,3.4,"#B67352") }
                p.glow(x,y-32,18,8,"#FFBA75",0.53)
            }
            p.glow(1070,840,523,64,"#FFE198",0.24)
        }
    }
}
