import Foundation

extension CinemaLighting {
    /// One set, two sightlines. Only the elevation changes: the clock, train track,
    /// roof silhouettes and windows all retain their positions relative to each other.
    /// Everything is baked into the same VectorArt / Track data as a hand-built shot.
    struct District {
        static let themes: Set<String> = ["rain_night", "night_roof", "cyberpunk"]
        let roof: Bool
        let rain: Bool
        let neon: Bool
        let sequence: ClosedRange<Double>
        var key: String { neon ? "#FF8C8F" : "#FFAE60" }
        var fill: String { neon ? "#4AF1EC" : "#61DAEC" }
        private var lift: Double { roof ? 96 : 0 }
        private var rail: Double { 635 + lift }
        private let ink = "#061529"
        private let floor = 848.0
        private let gate = Rect(minX: -2, minY: -2, maxX: 1922, maxY: 1082)

        /// Auto links adjacent compatible shots only. A deliberate change of location
        /// starts a new run; never borrow a later district's weather through another set.
        init?(places: [String], index: Int, policy: String?, marks: [Marker], end: Double) {
            let urban = Self.themes
            guard policy != "independent", places.indices.contains(index),
                  marks.count == places.count, urban.contains(places[index]) else { return nil }
            var first = index, last = index
            while first > 0 && urban.contains(places[first - 1]) { first -= 1 }
            while last + 1 < places.count && urban.contains(places[last + 1]) { last += 1 }
            guard first != last || policy == "linked" else { return nil }
            let run = places[first...last]
            let street = run.first { $0 != "night_roof" }
            roof = places[index] == "night_roof"
            rain = street != nil
            neon = street == "cyberpunk"
            sequence = marks[first].time...(last + 1 < marks.count ? marks[last + 1].time : end)
        }

        /// Keep the incoming layer and its exposure keys. Both the GPU (uses art) and
        /// HTML (rebuilds the sprite from kind) must stop showing rooftop star sprites.
        static func carryRain(onto layer: inout Layer) {
            guard layer.particle?.kind == "stars" else { return }
            let sprite = PropFactory.particleSprite(kind: "rain", colorHex: nil)
            let drop = PropFactory.makeLayer(name: "", art: sprite, position: .zero, size: 70, order: 0)
            layer.art = drop.art
            layer.bounds = drop.bounds
            layer.particle = ParticleSettings.named("rain", canvas: Vec2(1920, 1080))
            layer.tags.removeAll { $0 == "stars" }
            layer.tags.append("rain")
        }

        func skyline(_ p: inout Plate) {
            // The street is under the cloud ceiling. The roof reveals more sky above
            // the *same* backlit cloud bank, without flipping the key or changing time.
            let h = lift / 1080
            let sky: Stops = [(0, "#08132B"), (0.22 + h, neon ? "#392857" : "#1F4166"),
                              (0.42 + h, neon ? "#81517B" : "#537D9A"),
                              (0.61 + h, neon ? "#E98789" : "#FFC18B"), (1, "#16213B")]
            p.gradient(gate, sky)
            p.wash(0.18, 0.48 + h, 0.5, fill, neon ? 0.26 : 0.13)
            p.wash(0.81, 0.40 + h, 0.33, key, 0.32)
            if !rain {
                p.glow(818, 174, 225, 225, "#ADC3F6", 0.48)
                p.paint(Shapes.circle(center: Vec2(818,174), r: 56), "#FFF3DC", 1,
                        ramp([(0,"#FFFAE6"), (1,"#E6B9A3")]))
            }
            cloudBank(&p)
            for band in 0...2 { blocks(&p, row: band) }
            clockTower(&p)
            p.glow(593, rail - 56, 445, 151, fill, 0.18)
            p.glow(1308, rail - 18, 450, 149, key, 0.19)
            viaduct(&p)
            // Metal tests the fallback alpha before drawing a gradient. The first
            // stop is transparent, but the fallback must be an opaque ink colour.
            let haze = Rect(minX:-2, minY:rail+52, maxX:1922, maxY:1082)
            p.paint(Shapes.rect(haze), "#0C1937", 1,
                    ramp([(0,"#0C193700"), (0.52,"#0C193785"), (1,"#071227")]))
        }

        private func cloudBank(_ p: inout Plate) {
            var rng = SeededRandom(seed: 1047)
            for i in 0..<19 {
                let x = rng.range(100, 1820)
                let y = rng.range(52, 402) + lift
                let w = min(rng.range(92, 400), x + 6, 1926 - x)
                let depth = rng.range(8, 56)
                let profile: [PathCommand] = [
                    .move(Vec2(x-w,y)),
                    .cubic(c1:Vec2(x-w*0.58,y-depth*0.22),c2:Vec2(x-w*0.4,y-depth),to:Vec2(x-w*0.14,y-depth*0.63)),
                    .quad(control:Vec2(x+w*0.13,y-depth*1.42),to:Vec2(x+w*0.5,y-depth*0.45)),
                    .quad(control:Vec2(x+w*0.63,y-depth*0.5),to:Vec2(x+w,y-depth*0.17)),
                    .quad(control:Vec2(x,y+depth*0.27),to:Vec2(x-w,y)), .close
                ]
                p.paint(profile, "#10254A", i%3 == 0 ? 0.41 : 0.24,
                        ramp([(0,"#10254A00"), (0.58,"#163055"), (1,"#6D88AC00")]))
                if i%3 == 0 {
                    p.glow(x, y, w*0.79, depth*0.15, x > 960 ? "#FFDFB5" : "#92D1EA", 0.20)
                }
            }
            // Breaks in the cloud, co-directed with the practical on the right.
            for (x,w) in [(1630.0,102.0), (1596,18), (1452,80), (1200,29)] {
                let shaft = Shapes.polygon([Vec2(x,135+lift),Vec2(x+w,135+lift),
                                            Vec2(x-408+2*w,638+lift),Vec2(x-408,638+lift)])
                p.paint(shaft,"#FFD6AD",0.13,ramp([(0,"#FFD6AD00"),(0.7,"#FFE1B8"),(1,"#FFE1B800")]))
            }
        }

        private func blocks(_ p: inout Plate, row: Int) {
            // Fixed slots, not a random skyline per cut. Windows and sill runs are
            // batched by hue to keep vector paths editable without hundreds of layers.
            var rng = SeededRandom(seed: 247 + 41*row)
            let step = [72.0,115,174][row]
            let depth = [0.47,0.68,0.94][row]
            let colors = ["#456689","#264866","#0E293F"]
            let count = Int(ceil(1920 / step))
            let pitch = [12.0,19,26][row]
            var panes = [[PathCommand]](repeating: [], count: 4)
            var rims = [PathCommand]()
            for i in 0..<count {
                let x = Double(i)*step - 1, w = min(step + 2, 1922 - x)
                let top = [370.0,451,546][row] + lift + rng.range(-70,50)
                    - 138 * pow(abs(x+w/2-960)/960, 1.6)
                let base = row == 2 ? 1036.0 : rail + 30
                let wall = HexColor.mix(colors[row], "#030D2D", rng.range(0,0.24))
                let face = Rect(minX:x,minY:top,maxX:x+w,maxY:base)
                let warm = x > 1030 ? "#CA8691" : "#4EB0C7"
                p.gradient(face, [(0,wall),(1,HexColor.mix(wall,warm,row == 2 ? 0.30 : 0.49))])
                p.rectangle(x, top, w*0.29, base-top, "#031332", 0.28)
                let crown = rng.range(6,22)
                if i%3 != 0 { p.rectangle(x+w*0.14, top-crown, w*0.53, crown+1, wall) }
                if i%5 == 1 {
                    let antenna = top-crown-rng.range(40,90)
                    p.line(x+w*0.33, top, x+w*0.33, antenna, wall, 2.4)
                    p.glow(x+w*0.33, antenna, 12, 13, "#FC644B", depth)
                    p.rectangle(x+w*0.33-1.6, antenna-2, 3.2, 4, "#FF9470")
                }
                rims += Shapes.line(Vec2(x,top),Vec2(x+w,top))
                rims += Shapes.line(Vec2(x+w*0.29,top),Vec2(x+w*0.29,base))
                let colW = w/8
                for r in 0..<Int(max(0,(rail-top)/pitch)) {
                    if rng.next() < 0.38 { continue }
                    let vx = x + colW * (rng.next() < 0.24 ? 0.41 : 2.86)
                    let vy = top + pitch * (Double(r) + 0.41)
                    let n = vx < x+w*0.29 ? 1 : 2 + Int(rng.next()*3)
                    let tint = Int(rng.next()*4)
                    for k in 0..<n {
                        let left = vx + Double(k)*colW
                        panes[tint] += Shapes.rect(Rect(minX:left,minY:vy,maxX:left+colW*0.66,maxY:vy+pitch*0.31))
                    }
                }
                if neon && i%3 == 0 {
                    p.rectangle(x+2,top+4,4,(rail-top)*0.73,i%2==0 ? fill : key,0.84)
                }
            }
            p.stroke(rims, "#8DBBD3", 1.9, 0.26)
            let lit = ["#FFDC9D", "#8FD8FF", "#A3A3CD", "#FFA578"]
            for i in lit.indices { p.paint(panes[i],lit[i],depth * (i == 0 ? 0.89 : 0.51)) }
            p.glow(974,rail-54,951,224,row == 0 ? "#FFE4C1" : "#517392",row == 2 ? 0.22 : 0.46)
        }

        /// A recognisable silhouette in both lenses: four buttresses, copper spire,
        /// semicircular pediment, illuminated glass dial and two-storey arcade.
        private func clockTower(_ p: inout Plate) {
            let x = 1360.0, y = 264 + lift
            let stone = "#19334A", copper = "#A26655", rim = "#FFCE88"
            p.glow(x,y-32,386,266,key,0.31)
            p.rectangle(x-83,y-88,173,rail-y+116,ink)
            p.gradient(Rect(minX:x-69,minY:y-100,maxX:x+68,maxY:rail+50),
                       [(0,"#735267"),(0.4,"#294264"),(1,"#101C39")])
            p.rectangle(x-100,y-56,22,rail-y+56,stone)
            p.rectangle(x+68,y-76,27,rail-y+76,copper,0.60)
            let spire = Shapes.polygon([Vec2(x-89,y-72),Vec2(x-43,y-111),Vec2(x-26,y-162),
                                        Vec2(x,y-217),Vec2(x+26,y-162),Vec2(x+43,y-111),Vec2(x+89,y-72)])
            p.paint(spire, stone, 1, ramp([(0,"#0D253E"),(0.36,"#21506A"),(0.79,"#183B55"),(1,"#E28F63")],
                                          from:Vec2(0,0.5),to:Vec2(1,0.5)))
            p.stroke([.move(Vec2(x,y-214)),.line(Vec2(x+14,y-146)),.line(Vec2(x+33,y-100)),
                      .line(Vec2(x+58,y-68))], rim, 2.6, 0.65)
            p.line(x,y-204,x,y-252,ink,3.5)
            p.glow(x,y-249,35,35,"#FF5C39",0.77)
            p.paint(Shapes.circle(center:Vec2(x,y-249),r:3.5),"#FFD28A")
            for h in [67.0,82.0,129.0,152.0] {
                let w = h > 110 ? 37.0 : 93.0
                p.rectangle(x-w,y-h,2*w,8,ink)
                p.rectangle(x-w,y-h,2*w,2,rim,0.83)
            }
            for i in [-1.0,1.0] {
                let u = x+i*79
                p.paint(Shapes.polygon([Vec2(u-11,y-69),Vec2(u,y-129),Vec2(u+11,y-69)]), ink)
                p.line(u+7,y-70,u+7,rail,rim,2.7,i > 0 ? 0.67 : 0.27)
                p.line(u-5,y-69,u-5,rail,ink,7)
                p.rectangle(u-13,y-75,26,7,stone)
                p.rectangle(u-12,y-73,26,2,rim)
            }
            for k in 0..<5 {
                let u = x-48+Double(k)*24
                let path = Shapes.roundedRect(Rect(minX:u-7,minY:y+115,maxX:u+7,maxY:y+246),radius:7)
                p.paint(path, "#FFC983",0.86,ramp([(0,"#FFEFBE"),(0.26,"#FFAB70"),(1,"#A15451")]))
                p.line(u,y+123,u,y+248,ink,2,0.68)
            }
            for h in [72.0,80,97,149,181,202,246,252] {
                p.rectangle(x-76,y+h,152,5,ink)
                p.rectangle(x-76,y+h,152,1.7,rim,0.7)
            }
            let c = Vec2(x,y)
            p.glow(x,y,165,188,"#FFB353",0.42)
            for (r,col) in [(72.0,ink),(69,copper),(66,"#182035"),(61,rim),(59,"#6E3930")] {
                p.paint(Shapes.circle(center:c,r:r),col)
            }
            p.paint(Shapes.circle(center:c,r:55),"#FFDD96",1,
                    ramp([(0,"#FFFFDA"),(0.73,"#FFE391"),(1,"#F69A4B")],from:Vec2(0.5,0.5),radius:0.5))
            var marks = [PathCommand]()
            for i in 0..<12 {
                let a = Double(i)*Double.pi/6
                let axis = Vec2(cos(a),sin(a))
                marks += Shapes.line(c+axis*Double(i%3 == 0 ? 37 : 42), c+axis*49)
            }
            p.stroke(marks,"#562C2C",3.9)
            p.stroke([.move(c+Vec2(-24,-17)),.line(c),.line(c+Vec2(33,-28))],"#352130",5.2)
            p.paint(Shapes.circle(center:c,r:6),"#502635")
            p.glow(x,y+92,171,55,key,0.25)
            p.glow(x,y-2,184,3.4,"#FFF3C7",0.25)
        }

        private func viaduct(_ p: inout Plate) {
            let y = rail
            let steel = "#162D46"
            p.glow(942,y,943,73,"#FFC493",0.27)
            p.rectangle(-2,y,1924,39,ink)
            p.rectangle(-2,y+5,1924,14,steel)
            p.rectangle(-2,y,1924,2.4,"#F6BC91")
            p.rectangle(-2,y+28,1924,3,"#4B7092")
            var braces = [PathCommand](), bolts = [PathCommand]()
            for bay in 0..<5 {
                let x = Double(bay)*384
                p.rectangle(x-22,y+31,44,261,ink)
                p.rectangle(x+18,y+31,6,261,"#325272")
                p.rectangle(x-38,y+26,76,39,steel)
                p.rectangle(x-40,y+33,80,3,ink)
                let arch: [PathCommand] = [.move(Vec2(x+12,y+174)),
                    .cubic(c1:Vec2(x+80,y-3), c2:Vec2(x+304,y-3), to:Vec2(x+372,y+174))]
                p.stroke(arch,ink,15)
                p.stroke(arch,"#517185",2.7)
                for n in 0..<8 {
                    let dx = x+Double(n)*48
                    braces += [.move(Vec2(dx,y+27)),.line(Vec2(dx+24,y+6)),.line(Vec2(dx+48,y+27))]
                    bolts += Shapes.circle(center:Vec2(dx+24,y+6),r:2.4)
                }
                let pole = x+60
                p.line(pole,y+1,pole,y-125,steel,5)
                p.line(pole,y-117,pole+35,y-90,steel,3)
                p.rectangle(pole-12,y-122,47,5,steel)
                p.stroke([.move(Vec2(x,y-116)),.quad(control:Vec2(x+192,y-83),to:Vec2(x+384,y-116))],ink,1.9,0.86)
                p.line(x,y-88,x+384,y-88,steel,2)
                p.glow(pole+12,y-121,30,34,key,0.56)
                p.rectangle(pole+8,y-124,8,5,"#FFE7BA")
            }
            p.stroke(braces,"#49708D",2,0.67)
            p.paint(bolts,"#FFC684",0.84)
        }

        /// Position depends on the sequence clock, never shot-local time. This also
        /// means scrubbing backwards across an edit does not respawn the train.
        func trainOffset(_ time: Double) -> Double {
            let centre = (sequence.lowerBound+sequence.upperBound)*0.5
            let seconds = max(1,sequence.upperBound-sequence.lowerBound)
            let speed = min(380,max(175,3500/seconds))
            return (centre-time)*speed
        }

        func tram() -> Plate {
            var p = Plate()
            let y = rail
            let head = 633.0
            p.glow(head-10,y-21,117,31,"#FFCE85",0.65)
            p.glow(head-10,y-21,135,4,"#FFE9BE",0.58)
            p.rectangle(head+10,y-29,642,15,ink)
            for i in 0..<3 {
                let x = head+Double(i)*219
                p.rectangle(x+21,y-6,168,6,ink)
                p.rectangle(x+53,y-61,99,7,"#162E41")
                let shell = Shapes.roundedRect(Rect(minX:x,minY:y-56,maxX:x+214,maxY:y-6),radius:10)
                p.paint(shell,ink,1,ramp([(0,"#678797"),(0.09,"#304C61"),(0.47,"#11253C"),(1,"#0B1531")]))
                p.rectangle(x,y-20,214,6,"#CA684A")
                p.rectangle(x,y-19,214,1.8,"#FFC079")
                for j in 0..<8 {
                    let u = x+11+Double(j)*25
                    let pane = Shapes.roundedRect(Rect(minX:u,minY:y-47,maxX:u+18,maxY:y-27),radius:3)
                    p.paint(pane,"#FFDE91",(i+j)%4 == 1 ? 0.36 : 0.94,
                            ramp([(0,"#FFF6CA"),(1,"#EE9959")]))
                    if j%3 == 0 { p.line(u+9,y-46,u+9,y-26,ink,2) }
                }
                p.glow(x+110,y-35,137,37,key,0.20)
            }
            p.stroke([.move(Vec2(927,y-59)),.line(Vec2(893,y-76)),.line(Vec2(953,y-88))], ink, 3.6)
            p.line(933,y-88,973,y-88,ink,4)
            p.glow(head,y-21,33,18,"#FFF6B6",0.95)
            p.paint(Shapes.circle(center:Vec2(head,y-21),r:5),"#FFFBE1")
            p.rectangle(head+648,y-22,4,9,"#FF693F")
            return p
        }

        // The physical ground and the structures attached to it share the actor's
        // world transform. In particular, the lit seams never slide under planted feet.
        func stage(_ p: inout Plate) {
            if roof {
                cistern(&p)
                parapet(&p)
            } else {
                shelter(&p)
            }
            practical(&p)
            paving(&p)
        }

        private func shelter(_ p: inout Plate) {
            let left = -320.0
            let frame = "#08182C"
            let roofEdge = [Vec2(left,-4),Vec2(474,-4),Vec2(414,58),Vec2(left,236)]
            p.paint(Shapes.polygon(roofEdge),frame)
            p.line(left,229,414,53,"#365373",11)
            p.line(-52,160,357,61,fill,5,0.75)
            p.line(8,140,312,68,"#C6FCFF",2)
            p.glow(145,113,305,98,fill,0.28)
            p.rectangle(77,138,63,710,frame)
            p.rectangle(111,143,18,705,"#183A53")
            p.rectangle(134,136,5,712,fill,0.65)
            p.rectangle(53,737,108,112,frame)
            p.rectangle(58,740,102,8,"#2E5270")
            p.stroke([.move(Vec2(139,387)),.quad(control:Vec2(134,193),to:Vec2(362,69))],frame,19)
            p.stroke([.move(Vec2(146,383)),.quad(control:Vec2(142,200),to:Vec2(368,72))],fill,3,0.65)
            p.stroke([.move(Vec2(305,82)),.quad(control:Vec2(823,193),to:Vec2(1124,-5))],frame,4)
            p.stroke([.move(Vec2(312,82)),.quad(control:Vec2(687,278),to:Vec2(1101,-5))],frame,3)
            // Enamel station sign with a backlit rail symbol; no platform fonts needed.
            let sign = p.shapes.count
            let panel = Shapes.roundedRect(Rect(minX:137,minY:395,maxX:238,maxY:628),radius:16)
            p.paint(panel,frame)
            p.stroke(panel,fill,4,0.6)
            p.paint(Shapes.roundedRect(Rect(minX:151,minY:413,maxX:224,maxY:499),radius:12),fill)
            p.rectangle(159,433,57,27,ink)
            p.rectangle(185,433,5,27,fill)
            for x in [164.0,211] {
                p.paint(Shapes.circle(center:Vec2(x,485),r:5),ink)
                p.line(187+(x-187)*0.75,498,x,511,fill,5)
            }
            for w in [0.0,23,46] {
                p.stroke([.move(Vec2(167,544+w)),.line(Vec2(187,531+w)),.line(Vec2(207,544+w))],fill,5)
            }
            p.glow(197,457,114,182,fill,0.42)
            // Mount on the outside of the post, clear of the actor's opening silhouette.
            for i in sign..<p.shapes.count {
                p.shapes[i].commands = VectorArt.transformed(p.shapes[i].commands, by: .translation(Vec2(-161, 0)))
            }
            p.glow(225,704,260,143,fill,0.23)
            p.rectangle(-320,816,2560,34,ink)
            p.rectangle(-320,816,2560,3,"#71A2B5")
            for x in stride(from:-300.0,through:2220,by:252) {
                p.rectangle(x,827,104,4,"#52778E")
                p.rectangle(x,835,104,3,"#243F5D")
            }
        }

        private func cistern(_ p: inout Plate) {
            // The upper deck exposes the service tank and its criss-cross support.
            let x = 102.0
            for side in [-1.0,1.0] {
                let a = x+side*114, b = x-side*114
                p.line(a,512,a,floor,ink,19)
                p.line(a,534,b,785,ink,11)
                p.line(a+5,517,a+5,floor,"#41617C",3)
            }
            let tank = Rect(minX:x-145,minY:244,maxX:x+145,maxY:518)
            p.paint(Shapes.rect(tank),ink,1,ramp([(0,"#10253E"),(0.39,"#081932"),(0.86,"#264961"),(1,"#71A7BA")],
                                                from:Vec2(0,0.5),to:Vec2(1,0.5)))
            p.paint(Shapes.polygon([Vec2(x-167,248),Vec2(x,162),Vec2(x+167,248)]),ink)
            p.line(x,162,x+167,248,fill,3,0.60)
            p.line(x,169,x,101,ink,7)
            for h in [251.0,286,366,448,507] {
                p.rectangle(x-151,h,302,11,ink)
                p.rectangle(x-151,h,302,2,"#49728A")
            }
            p.rectangle(242,206,6,448,ink)
            p.rectangle(271,206,6,448,ink)
            for y in stride(from:222.0,through:642,by:27) { p.line(245,y,274,y,ink,5) }
            p.rectangle(244,490,52,11,fill)
            p.glow(264,493,145,102,fill,0.52)
            p.stroke([.move(Vec2(-5,39)),.quad(control:Vec2(320,219),to:Vec2(677,-8))],ink,4)
        }

        private func parapet(_ p: inout Plate) {
            p.rectangle(-320,791,2560,58,ink)
            p.rectangle(-320,792,2560,7,"#496982")
            p.rectangle(-320,794,2560,1.8,"#AED4E6")
            p.rectangle(-320,806,2560,8,"#233655")
            p.rectangle(-320,686,2560,12,ink)
            p.rectangle(-320,686,2560,2.5,"#A9BCCE")
            for x in stride(from:-270.0,through:2180,by:238) {
                p.rectangle(x,694,11,103,ink)
                p.rectangle(x+8,697,3,99,"#638499",0.58)
                p.rectangle(x-4,780,19,15,ink)
                p.rectangle(x+22,814,43,4,"#496982")
            }
        }

        /// A warm practical from upper right and a cool fill from left keep the
        /// direction of the character's rim light credible through the change of set.
        private func practical(_ p: inout Plate) {
            let x = 1836.0
            let y = roof ? 241.0 : 189.0
            let lamp = x-143
            p.rectangle(x-13,y-79,26,floor-y+79,ink)
            p.rectangle(x-12,y-66,5,floor-y+66,key,0.47)
            p.rectangle(x-29,719,58,floor-719,ink)
            p.rectangle(x-31,717,62,9,"#4A4551")
            p.line(x,y-43,lamp,y-43,ink,12)
            p.line(x,y+84,lamp+26,y-43,ink,9)
            p.line(x-6,y+63,lamp+39,y-44,key,2,0.62)
            p.line(lamp,y-41,lamp,y,ink,9)
            p.stroke([.move(Vec2(x,y-68)), .quad(control:Vec2(2011,y+89),to:Vec2(2240,23))],ink,5)
            p.stroke([.move(Vec2(x,y-68)), .quad(control:Vec2(1593,y-29),to:Vec2(1454,-7))],ink,4)
            if roof {
                for f in [0.10,0.29,0.48,0.67,0.84] {
                    let g = 1-f
                    let a = Vec2(x,y-68)*(g*g) + Vec2(1593,y-29)*(2*f*g) + Vec2(1454,-7)*(f*f)
                    p.line(a.x,a.y,a.x,a.y+15,ink,4)
                    p.glow(a.x,a.y+17,27,33,key,0.74)
                    p.paint(Shapes.circle(center:a+Vec2(0,17),r:5),"#FFEAAD")
                }
            }
            let beam = Shapes.polygon([Vec2(lamp-27,y),Vec2(lamp+27,y),
                                       Vec2(lamp+434,floor),Vec2(lamp-521,floor)])
            p.paint(beam,key,0.31,ramp([(0,"#FFCE7D"),(1,"#FFB07200")]))
            p.glow(lamp,y+42,299,231,key,0.58)
            p.paint(Shapes.polygon([Vec2(lamp-62,y+8), Vec2(lamp-24,y-17),
                                    Vec2(lamp+24,y-17), Vec2(lamp+62,y+8)]),ink)
            p.rectangle(lamp-62,y+5,124,7,"#1C2837")
            p.paint(Shapes.ellipse(center:Vec2(lamp,y+14),rx:49,ry:8),"#FFF6CF")
            p.glow(lamp,y+15,129,45,key,0.86)
            p.glow(lamp,y+17,86,13,"#FFFFBD",0.97)
            p.glow(lamp,floor,357,112,key,0.52)
        }

        private func paving(_ p: inout Plate) {
            // 320 units of lateral room at either edge accommodate the tracking camera.
            let ground = Rect(minX:-320,minY:floor,maxX:2240,maxY:1088)
            p.gradient(ground, [(0,"#47667F"),(0.06,"#233B57"),(0.58,"#14273F"),(1,"#06142C")])
            p.rectangle(-320,floor,2560,2.7,"#9CB4BE")
            p.glow(837,963,513,88,"#7198AD",0.25)
            var rng = SeededRandom(seed: 812)
            for (x,c,w) in [(233.0,fill,180.0),(503,"#B9E8F2",109),(1016,"#C7E4ED",110),
                            (1360,"#FFCA8A",113),(1693,key,217),(1994,"#F5A977",64)] {
                let intensity = x == 1693 || x == 233 ? 0.68 : 0.29
                p.glow(x,924,w*1.25,151,c,intensity)
                var glints = [PathCommand]()
                for _ in 0..<27 {
                    let f = rng.next(), y = floor+f*223
                    let u = x+rng.range(-0.76,0.72)*w*(0.38+f), length = w*rng.range(0.06,0.59)
                    glints += Shapes.polygon([Vec2(u-length*0.61,y),Vec2(u,y-0.6),Vec2(u+length*0.5,y-0.3),
                                              Vec2(u+length*0.22,y+1.2+f*3.6)])
                }
                p.paint(glints,c,intensity*0.81)
            }
            for x in stride(from:-315.0,through:2230,by:342) {
                let edge = 960 + (x-960)*0.52
                p.line(edge,floor,x,1088,ink,3.5,0.77)
                p.line(edge+3,floor,x+5,1088,"#91B1CC",1.7,0.37)
            }
            for y in [862.0,911,1004] {
                p.rectangle(-320,y,2560,2.1,"#051024",0.72)
                p.rectangle(-320,y+3,2560,1.4,"#7294A8",0.51)
            }
            var droplets = [PathCommand]()
            for _ in 0..<35 {
                let x = rng.range(-230,2160), y = rng.range(869,1076), r = rng.range(7,30)
                droplets += [.move(Vec2(x-r,y)),.quad(control:Vec2(x,y+r*0.39),to:Vec2(x+r,y))]
                if r > 19 { droplets += [.move(Vec2(x-r*0.72,y)),.quad(control:Vec2(x,y-r*0.24),to:Vec2(x+r*0.72,y))] }
            }
            p.stroke(droplets,"#BADBEF",1.5,0.36)
        }
    }
}

private extension CinemaLighting.Plate {
    mutating func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double,
                       _ color: String, _ width: Double, _ opacity: Double = 1) {
        stroke(Shapes.line(Vec2(x1,y1),Vec2(x2,y2)),color,width,opacity)
    }
}
