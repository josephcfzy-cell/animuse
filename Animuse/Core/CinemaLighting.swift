import Foundation

/// The cinema pass composes three depth planes from ordinary editable vector layers.
/// No renderer hooks: editor, Metal export and HTML all evaluate the same scene and tracks.
/// Authored in the director's 1920×1080 gate. Never upgrade an existing portrait project.
enum CinemaLighting {
    private static let center = Vec2(960, 540)
    private static let gate = Rect(minX: -2, minY: -2, maxX: 1922, maxY: 1082)
    private static let nightSets = ["rain_night", "night_roof", "cyberpunk", "space"]

    /// Paragraph films use one editable set per location instead of a
    /// backdrop copy per cut. Bake one world-space ferry and lighthouse
    /// timeline across the film; returning to the pier never restarts it.
    /// The camera supplied by the director can pan or cut independently.
    static func installHarborSet(in p:inout Project) -> Bool {
        guard p.layers.isEmpty, p.canvasWidth == 1920, p.canvasHeight == 1080,
              p.frameRate == 24, (6...60).contains(p.duration),
              let frames = p.frameClock.count(seconds:p.duration),
              let harbor = Harbor(places:["lighthouse_bay"],index:0,policy:"linked",
                  marks:[Marker(time:0,name:"灯塔湾",colorHex:"#FAB956")],end:p.duration) else { return false }
        let tags = ["scene","lighthouse_bay","cinema-harbor"]
        func plate(_ title:String,_ tag:String,_ art:Plate,_ order:Int,_ scale:Double) -> Layer {
            var layer = Layer(name:title,kind:.vector,order:order,bindingMode:.rigid,tags:tags+[tag])
            setPlate(art,on:&layer,resolution:scale)
            if scale != 1 {
                layer.anim.scaleX.setKey(time:0,value:1/scale)
                layer.anim.scaleY.setKey(time:0,value:1/scale)
            }
            return layer
        }
        var far = Plate()
        harbor.skyline(&far)
        let backdrop = plate("岬角与晚霞","cinema-far",far,-620,1)
        p.layers.append(backdrop)
        for (i,part) in Harbor.Part.allCases.enumerated() {
            var layer = plate(part.label,"harbor-"+part.rawValue,harbor.art(part),-580+i,part.resolution)
            // Unlike the 2-frame lens approximation on older film plates,
            // sample exact world motion, including hold→sail transitions.
            for f in 0..<frames {
                let t = p.frameClock.seconds(f)
                let m = harbor.motion(part,time:t)
                if part != .signal {
                    layer.anim.x.keys.append(Keyframe(time:t,value:m.x,easing:.linear))
                    layer.anim.y.keys.append(Keyframe(time:t,value:m.y,easing:.linear))
                }
                if part == .signal || part == .ripples {
                    layer.anim.opacity.keys.append(Keyframe(time:t,value:m.opacity,easing:.linear))
                }
            }
            p.layers.append(layer)
        }
        var ground = Plate(), near = Plate()
        harbor.pier(&ground)
        harbor.reeds(&near)
        p.layers.append(plate("栈桥与缆绳","harbor-pier",ground,-410,0.3))
        p.layers.append(plate("海草与近景灯","cinema-near",near,410,0.18))
        return true
    }

    static func apply(to project: inout Project, continuity: String? = nil) {
        let marks = project.markersList
        guard project.canvasWidth == 1920, project.canvasHeight == 1080, project.fps > 0,
              (3...6).contains(marks.count), !project.layers.contains(where: { $0.tags.contains("cinema-light") })
        else { return }
        let camera = project.camera
        let frame = 1 / project.frameRate
        let places = marks.indices.map { index in
            let shot = "shot-\(index + 1)"
            return project.layers.first { $0.tags.contains(shot) && $0.tags.contains("backdrop") }?
                .tags.compactMap { SceneComposer.theme(id: $0)?.id }.first ?? ""
        }
        var applied = false
        for (i, mark) in marks.enumerated() {
            let tag = "shot-\(i + 1)"
            let end = i + 1 < marks.count ? marks[i + 1].time : project.duration
            guard end - mark.time > frame,
                  let bg = project.layers.firstIndex(where: { $0.tags.contains(tag) && $0.tags.contains("backdrop") }),
                  let theme = SceneComposer.theme(id: places[i]) else { continue }
            let district = District(places: places, index: i, policy: continuity, marks: marks, end: project.duration)
            let harbor = Harbor(places: places, index: i, policy: continuity, marks: marks, end: project.duration)
            let look = Look(theme.id, progress: Double(i) / Double(marks.count - 1), district: district)
            let exposure = project.layers[bg].anim.opacity
            let prefix = String(format: "%02d · ", i + 1)
            let window = mark.time...(end - frame)
            let guardBand = overscan(camera: camera, window: window, frame: frame)

            // Reuse the full-resolution backdrop instead of adding another screen-sized raster.
            var back = Plate()
            if let harbor {
                harbor.skyline(&back)
                project.layers[bg].tags += ["cinema-harbor", "lighthouse"]
                project.layers[bg].name = prefix + "灯塔湾 · 岬角与晚霞"
            } else if let district {
                district.skyline(&back)
                project.layers[bg].tags += ["cinema-district", "clock-tower", district.roof ? "roof-level" : "street-level"]
                project.layers[bg].name = prefix + (district.roof ? "钟楼区 · 天台远景" : "钟楼区 · 高架远景")
            } else if look.urban {
                skyline(&back, look)
            } else if look.id == "space" {
                cosmos(&back, look)
            } else {
                back.shapes = project.layers[bg].art?.shapes ?? []
                back.wash(0.28, 0.23, 0.62, look.key, 0.14)
                back.gradient(gate, [(0, "#18203945"), (0.47, "#32387300"), (1, "#03193346")])
            }
            setPlate(back, on: &project.layers[bg], resolution: 1)
            project.layers[bg].tags.append("cinema-far")
            animate(&project.layers[bg], camera: camera, window: window, resolution: 1,
                    depth: harbor != nil ? 0.31 : (look.night ? 0.33 : 0.65), guardBand: guardBand)
            if let harbor {
                let backdrop = project.layers[bg]
                for (j, part) in Harbor.Part.allCases.enumerated() {
                    let plane = harborLayer(part, in: harbor, background: backdrop, window: window, frame: frame,
                                            order: -440 + 10*j + i, prefix: prefix, tags: ["scene",theme.id,tag])
                    project.layers.append(plane)
                }
            }
            if let district {
                // A second, slim strip follows the exact same camera as the track it rides on.
                var tram = Layer(name: prefix + "高架电车", kind: .vector, order: -400 + i, bindingMode: .rigid,
                                 tags: ["scene", theme.id, tag, "cinema-tram"])
                tram.anim.opacity = duplicate(exposure)
                setPlate(district.tram(), on: &tram, resolution: 0.5)
                animate(&tram, camera: camera, window: window, resolution: 0.5,
                        depth: 0.33, guardBand: guardBand, movement: district.trainOffset)
                project.layers.append(tram)
            }

            var light = Plate()
            if let harbor {
                harbor.pier(&light)
            } else if let district {
                district.stage(&light)
            } else {
                light.wash(0.8, 0.45, 0.46, look.key, look.night ? 0.17 : 0.11)
                light.wash(0.17, 0.53, 0.45, look.fill, look.night ? 0.22 : 0.12)
                if look.urban { street(&light, look) }
                else if look.id == "space" { lunarGround(&light, look) }
                else { settingLight(&light, look) }
            }
            var key = Layer(name: prefix + "主光与环境", kind: .vector, order: -100 + i, bindingMode: .rigid,
                            tags: ["scene", theme.id, tag, "cinema-light"])
            key.anim.opacity = duplicate(exposure)
            if district != nil || harbor != nil {
                // Physical 1:1 ground: extend the platform, never scale it to follow a pan.
                // Two-by backing scale: a 2560-wide plate at 0.3 uses about 1536×660 pixels.
                let resolution = 0.30
                setPlate(light, on: &key, resolution: resolution)
                key.anim.scaleX.setKey(time: mark.time, value: 1 / resolution)
                key.anim.scaleY.setKey(time: mark.time, value: 1 / resolution)
                key.tags.append(harbor == nil ? "wet-platform" : "harbor-pier")
                if harbor != nil { key.name = prefix + "栈桥与缆绳" }
            } else {
                setPlate(light, on: &key, resolution: 0.33)
                animate(&key, camera: camera, window: window, resolution: 0.33, depth: 0.92, guardBand: guardBand)
            }

            var near = Plate()
            foreground(&near, look)
            harbor?.reeds(&near)
            var lens = Layer(name: prefix + "近景与镜边", kind: .vector, order: 780 + i, bindingMode: .rigid,
                             tags: ["scene", theme.id, tag, "cinema-near"])
            lens.anim.opacity = duplicate(exposure)
            setPlate(near, on: &lens, resolution: 0.18)
            animate(&lens, camera: camera, window: window, resolution: 0.18, depth: nil)
            project.layers += [key, lens]
            if let idx = project.layers.firstIndex(where: { $0.kind == .particle && $0.tags.contains(tag) }) {
                if district?.rain == true { District.carryRain(onto: &project.layers[idx]) }
                weather(&project.layers[idx], wide: district?.rain == true)
            }
            applied = true
        }
        if applied {
            finishCast(&project)
            CinemaHeroDetail.finish(&project)
        }
    }

    /// Reuse the exact backdrop transform, including overscan and lens breathing.
    /// Cues are baked as ordinary layer keys. Opacity cannot bleed into adjacent cuts.
    private static func harborLayer(_ part: Harbor.Part, in harbor: Harbor, background: Layer,
                                    window: ClosedRange<Double>, frame: Double, order: Int,
                                    prefix: String, tags: [String]) -> Layer {
        var layer = Layer(name: prefix + part.label, kind: .vector, order: order, bindingMode: .rigid,
                          tags: tags + ["harbor-" + part.rawValue])
        setPlate(harbor.art(part), on: &layer, resolution: part.resolution)
        let rate = (1/frame).rounded()
        let first = Int((window.lowerBound*rate).rounded())
        let last = Int((window.upperBound*rate).rounded())
        let signaling = part == .signal || part == .ripples
        if signaling {
            let initial = first == 0 ? harbor.motion(part, time: 0).opacity : 0
            layer.anim.opacity = Track(defaultValue: initial, isDiscrete: true)
            layer.anim.opacity.setKey(time: 0, value: initial, easing: .linear)
        } else {
            layer.anim.opacity = duplicate(background.anim.opacity)
        }
        for f in first...last {
            let t = Double(f)/rate
            let motion = harbor.motion(part, time: t)
            if signaling {
                layer.anim.opacity.setKey(time: t, value: motion.opacity, easing: .linear)
            }
            guard (f-first)%2 == 0 || f == last else { continue }
            let scale = background.anim.scaleX.value(at: t)
            let x = background.anim.x.value(at: t) + motion.x*scale
            let y = background.anim.y.value(at: t) + motion.y*scale
            layer.anim.x.setKey(time: t, value: x, easing: .linear)
            layer.anim.y.setKey(time: t, value: y, easing: .linear)
            layer.anim.scaleX.setKey(time: t, value: scale/part.resolution, easing: .linear)
            layer.anim.scaleY.setKey(time: t, value: scale/part.resolution, easing: .linear)
        }
        if signaling, let cut = background.anim.opacity.keys.last, cut.value == 0 {
            layer.anim.opacity.setKey(time: cut.time, value: 0, easing: .linear)
        }
        return layer
    }

    // Track keys own their identities; selecting a light key must not select a backdrop key.
    private static func duplicate(_ track: Track) -> Track {
        var copy = track
        for i in copy.keys.indices { copy.keys[i].id = UUID() }
        return copy
    }

    /// Broad washes and lens bloom do not need full-size textures. Scale their source geometry
    /// about the optical axis and undo that scale on ordinary layer tracks. The much sharper
    /// skyline, actors, type and props retain their original resolution.
    private static func setPlate(_ p: Plate, on layer: inout Layer, resolution r: Double) {
        var art = VectorArt(shapes: p.shapes)
        if r != 1 {
            let t = AffineTransform.translation(center) * .scale(r, r) * .translation(-center)
            art = art.transformed(by: t)
            for i in art.shapes.indices { art.shapes[i].strokeWidth *= r }
            art.bounds = VectorArt.computeBounds(art.shapes)
        }
        layer.art = art
        layer.bounds = art.bounds
        layer.pivot = center
    }

    /// A tracking shot may pan farther than a centered lens covers. Solve the extra
    /// margin in screen units once per take: recomputing it per key creates a visible
    /// zoom-out and zoom-in whenever a traveling camera crosses the canvas center.
    private static func overscan(camera: CameraAnimation, window: ClosedRange<Double>, frame: Double) -> Double {
        var margin = 0.0
        let count = max(1, min(1440, Int(((window.upperBound - window.lowerBound) / frame).rounded())))
        for k in 0...count {
            let t = window.lowerBound + (window.upperBound - window.lowerBound) * Double(k) / Double(count)
            let z = camera.zoom.value(at: t)
            let x = abs(camera.x.value(at: t) - center.x) / center.x
            let y = abs(camera.y.value(at: t) - center.y) / center.y
            margin = max(margin, 1 + z * (max(x, y) - 1))
        }
        return margin
    }

    /// d=0 is fixed in screen space, d=1 moves with the actor's ground plane. Counter-dolly
    /// and counter-pan together, preserving screen coverage even on offset close-ups. Lens
    /// glints move against the camera within a narrow margin, never across the face or type.
    private static func animate(_ layer: inout Layer, camera: CameraAnimation, window: ClosedRange<Double>,
                                resolution: Double, depth: Double?, guardBand: Double = 0,
                                movement: ((Double) -> Double)? = nil) {
        let duration = window.upperBound - window.lowerBound
        let steps = min(32, max(12, Int(ceil(duration * 4))))
        for k in 0...steps {
            let f = Double(k) / Double(steps)
            let t = window.lowerBound + duration * f
            let zoom = max(0.1, camera.zoom.value(at: t))
            let pan = Vec2(camera.x.value(at: t), camera.y.value(at: t)) - center
            let shift: Vec2
            let size: Double
            if let depth {
                size = 1.012 + (zoom - 1 + guardBand) * depth
                let offset = (movement?(t) ?? 0) * size / zoom
                shift = pan * (1 - depth) + Vec2(offset, 0)
            } else {
                let x = max(-62, min(62, -0.35 * pan.x)) + (f - 0.5) * 30
                let y = max(-34, min(34, -0.22 * pan.y)) + 8 * sin(f * .pi)
                shift = pan + Vec2(x, y) / zoom
                size = 1.105 + min(0.09, (zoom - 1) * 0.06)
            }
            let scale = size / (zoom * resolution)
            layer.anim.x.setKey(time: t, value: shift.x, easing: .linear)
            layer.anim.y.setKey(time: t, value: shift.y, easing: .linear)
            layer.anim.scaleX.setKey(time: t, value: scale, easing: .linear)
            layer.anim.scaleY.setKey(time: t, value: scale, easing: .linear)
        }
    }

    private static func weather(_ layer: inout Layer, wide: Bool) {
        guard var p = layer.particle else { return }
        var intensity = 0.7
        switch p.kind {
        case "rain":
            // The particle engine spins each sprite. Compress the *field* after the spin
            // so drops read as fine, wind-driven streaks in both the GPU and SVG export.
            let squeeze = 0.073
            p.areaW = (wide ? 2860 : 2150) / squeeze
            p.areaH = wide ? 1510 : 1360
            p.count = wide ? 48 : 35
            p.sizeMin = 0.23; p.sizeMax = 0.57
            p.drift = Vec2(0, 1140); p.spin = 0
            layer.pivot = .zero
            layer.anim.scaleX.setKey(time: 0, value: squeeze)
            layer.anim.rotation.setKey(time: 0, value: 7)
            layer.anim.x.setKey(time: 0, value: wide ? -316 : -10)
            layer.anim.y.setKey(time: 0, value: wide ? -368 : -260)
            intensity = 0.46
        case "stars":
            p.areaH = 820
            p.sizeMin = 0.045; p.sizeMax = 0.18
            p.spin = 1.8
        default:
            p.sizeMin *= 0.5; p.sizeMax *= 0.5
        }
        layer.particle = p
        layer.anim.opacity.defaultValue *= intensity
        for i in layer.anim.opacity.keys.indices { layer.anim.opacity.keys[i].value *= intensity }
    }
}

private extension CinemaLighting {
    struct Look {
        let id: String
        let key: String
        let fill: String
        let night: Bool
        var urban: Bool { night && id != "space" }
        var roof: Bool { id == "night_roof" }
        var neon: Bool { id == "cyberpunk" }
        init(_ id: String, progress: Double, district: District?) {
            self.id = id
            self.night = nightSets.contains(id)
            if let district {
                key = district.key
                fill = district.fill
                return
            }
            // Preserve continuity within a location, gradually trading cool uncertainty
            // for warmth in the highlights rather than changing the actor's identity.
            let colors: (String, String)
            switch id {
            case "night_roof": colors = ("#FFB580", "#619FFF")
            case "cyberpunk": colors = ("#FF729A", "#35CFDF")
            case "space": colors = ("#F5AA8D", "#689DFF")
            case "forest": colors = ("#FFE397", "#61D6BD")
            case "snow_scape": colors = ("#FFF0C1", "#B4D6FF")
            case "stage": colors = ("#FFCF92", "#D08FFF")
            case "lighthouse_bay": colors = ("#FFBE72", "#55BACC")
            case "sunset_beach", "candy": colors = ("#FFB174", "#F19BBC")
            case "living_room", "classroom": colors = ("#FFD690", "#98B8DB")
            default: colors = ("#F29560", "#50C5D5")
            }
            key = HexColor.mix(colors.0, "#FFE5AD", 0.42 * progress)
            fill = HexColor.mix(colors.1, "#A5BDE9", 0.22 * progress)
        }
    }

}

extension CinemaLighting {
    typealias Stops = [(Double, String)]
    static func ramp(_ colors: Stops, from: Vec2 = Vec2(0.5, 0), to: Vec2 = Vec2(0.5, 1),
                     radius: Double? = nil) -> Gradient {
        Gradient(stops: colors.map { GradientStop(offset: $0.0, hex: $0.1) }, start: from, end: to,
                 radial: radius != nil, radius: radius)
    }

    struct Plate {
        var shapes: [VectorShape] = []
        mutating func paint(_ path: [PathCommand], _ color: String, _ opacity: Double = 1, _ gradient: Gradient? = nil) {
            guard !path.isEmpty else { return }
            shapes.append(VectorShape(fillHex: color, commands: path, opacity: opacity, gradient: gradient))
        }
        mutating func rectangle(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: String, _ opacity: Double = 1) {
            paint(Shapes.rect(Rect(minX: x, minY: y, maxX: x + w, maxY: y + h)), color, opacity)
        }
        mutating func stroke(_ path: [PathCommand], _ color: String, _ width: Double, _ opacity: Double = 1) {
            shapes.append(VectorShape(fillHex: "#00000000", strokeHex: color, strokeWidth: width, commands: path, opacity: opacity))
        }
        mutating func gradient(_ box: Rect, _ colors: Stops, _ opacity: Double = 1) {
            paint(Shapes.rect(box), colors.first?.1 ?? "#FFFFFF", opacity, ramp(colors))
        }
        mutating func wash(_ x: Double, _ y: Double, _ r: Double, _ color: String, _ intensity: Double) {
            paint(Shapes.rect(gate), color, intensity,
                  ramp([(0, color), (0.42, color + "83"), (1, color + "00")], from: Vec2(x,y), radius: r))
        }
        mutating func glow(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ color: String, _ intensity: Double) {
            paint(Shapes.ellipse(center: Vec2(x,y), rx: rx, ry: ry), color, intensity,
                  ramp([(0, color), (0.25, color + "9C"), (0.65, color + "25"), (1, color + "00")],
                       from: Vec2(0.5,0.5), radius: 0.5))
        }
    }
}

private extension CinemaLighting {
    /// A repeatable skyline: the same tower, beacon and window patterns survive reverse shots.
    static func skyline(_ plate: inout Plate, _ look: Look) {
        let sky: Stops
        if look.roof { sky = [(0,"#090F28"), (0.35,"#1E3465"), (0.59,"#87739C"), (0.78,"#F1AA83"), (1,"#413859")] }
        else if look.neon { sky = [(0,"#090920"), (0.44,"#37245E"), (0.8,"#BF528A"), (1,"#312454")] }
        else { sky = [(0,"#060E20"), (0.36,"#123751"), (0.72,"#42758E"), (1,"#F1AD7B")] }
        plate.gradient(gate, sky)
        plate.wash(0.5, 0.6, 0.52, look.fill, 0.24)
        if look.roof {
            stars(&plate, count: 92, seed: 23, bottom: 525)
            // Moon and a bank of low haze.
            plate.glow(415, 236, 250, 250, "#D6DCFF", 0.32)
            plate.paint(Shapes.circle(center: Vec2(415,236), r: 64), "#FFFCDB", 1,
                        ramp([(0,"#FFFFE4"),(0.62,"#FFEDCD"),(1,"#DDA582")]))
            for (x,y,w) in [(352.0, 268.0, 408.0), (540,256,300), (640,310,620)] {
                plate.glow(x,y,w,20,"#9994A8",0.55)
            }
        }
        var rng = SeededRandom(seed: look.roof ? 1338 : 1337)
        let horizon = look.roof ? 912.0 : 875.0
        for row in 0...2 {
            let far = row == 0
            let color = (look.roof ? ["#54557E","#333E65","#10213D"] :
                        (look.neon ? ["#53355F","#31214A","#140E2A"] : ["#28485D","#142D45","#0A182B"]))[row]
            var x = -30.0
            var windows = [[PathCommand]](repeating: [], count: 3)
            let lit = [look.key, look.fill, "#FFDFA2"]
            while x < 1920 {
                let w = rng.range(63,124) * (1 + Double(row) * 0.37)
                let edge = pow(abs(x + w/2 - 960) / 960, 1.5)
                let base = (look.roof ? 582.0 : 356.0) + Double(row) * (look.roof ? 80 : 135)
                let top = base + rng.range(-96, 102) - edge * (look.roof ? 96 : 230)
                let shade = HexColor.mix(color,"#060E20",rng.range(0,0.28))
                let wall = Rect(minX: x, minY: top, maxX: x + w, maxY: horizon + 12)
                plate.gradient(wall, [(0,shade), (1,HexColor.mix(shade, look.fill, far ? 0.32 : 0.12))])
                plate.rectangle(x,top,w*0.26,horizon - top, "#020B1B", 0.28)
                plate.rectangle(x,top,w,2.7,look.fill,0.28)
                let centerX = x + w * 0.57
                if rng.next() < 0.65 {
                    plate.rectangle(centerX - w * 0.17, top - 14, w * 0.34, 16, shade)
                    if rng.next() < 0.56 {
                        let h = rng.range(40,92)
                        plate.rectangle(centerX,top - h,2.6,h,shade)
                        plate.glow(centerX, top - h, 12, 12, "#FF7D68", 0.75)
                        plate.rectangle(centerX - 1, top - h - 1.5, 4, 4, "#FFB387")
                    }
                }
                let rise = [17.0, 24, 34][row]
                if look.neon && row == 1 {
                    plate.rectangle(x+2,top+6,5,0.62*(horizon-top), x < 810 ? look.key : look.fill, 0.82)
                }
                // Lit window runs, batched by hue rather than separate layers or hundreds of draw calls.
                for j in 0..<Int((horizon - top - 12) / rise) where rng.next() < (far ? 0.30 : 0.43) {
                    let ix = rng.next() < 0.54 ? 1 : (rng.next() < 0.64 ? 0 : 2)
                    let wx = x + w * (rng.next() < 0.4 ? 0.06 : 0.34)
                    let wy = top + 14 + Double(j) * rise
                    let length = w * rng.range(0.095,0.22)
                    let height = rng.range(3.0, 5.0) + Double(row) * 1.35
                    let count = rng.next() < 0.35 ? 2 : 1
                    for k in 0..<count {
                        let a = wx + Double(k) * (length + 7)
                        windows[ix] += Shapes.rect(Rect(minX: a, minY: wy, maxX: a + length, maxY: wy + height))
                    }
                }
                x += w - rng.range(0, 7)
            }
            for i in lit.indices { plate.paint(windows[i], lit[i], [0.28,0.50,0.77][row]) }
            if row != 2 { plate.wash(0.55, 0.73, 0.56, look.fill, far ? 0.13 : 0.10) }
        }
        let horizonGlow = look.roof ? "#F5A387" : look.fill
        plate.wash(0.54, 0.78, 0.46, horizonGlow, 0.26)
        // The floor on the middle plane is opaque; this catches any gap while scrubbing.
        plate.rectangle(-3,horizon,1926,1085-horizon,"#0D192B")
    }

    static func street(_ p: inout Plate, _ look: Look) {
        let floor = look.roof ? 866.0 : 845.0
        let pole = "#051322"
        if look.roof {
            // Parapet, aerial and lights on the near roof. No wires cross the actor's eyes.
            p.rectangle(-2, floor-22, 1924, 25, "#152039")
            p.rectangle(-2, floor-22, 1924, 3, "#ACB3CE", 0.8)
            p.rectangle(-2, floor-105, 1924, 8, pole)
            for x in stride(from: 46.0, through: 1920, by: 177) {
                p.rectangle(x, floor-104, 6, 88, pole)
            }
            p.rectangle(201, 328, 12, floor-328, pole)
            for (y,w) in [(358.0, 98.0),(402,142),(437,156)] {
                p.rectangle(207-w/2,y,w,6,pole)
            }
            p.rectangle(1748, 220, 9, floor-220, pole)
            p.stroke([.move(Vec2(1751,241)), .quad(control: Vec2(1610,379), to: Vec2(1330, -4))], pole, 4)
            p.stroke([.move(Vec2(1751,241)), .quad(control: Vec2(1930,290), to: Vec2(1980,100))], pole, 4)
            for u in [0.1,0.28,0.47,0.67,0.84] {
                let k = 1-u
                let q = Vec2(1751,241)*(k*k) + Vec2(1610,379)*(2*k*u) + Vec2(1330,-4)*(u*u)
                p.glow(q.x,q.y+10,42,42,look.key,0.47)
                p.paint(Shapes.circle(center: q+Vec2(0,8), r: 7), "#FFF2C4")
            }
        } else {
            // Side-lit bus shelter and hanging cable frame the wet boulevard.
            p.rectangle(-3, 0, 145, floor, pole)
            p.paint(Shapes.polygon([Vec2(0,-2),Vec2(520,-2),Vec2(379,80),Vec2(0,188)]), pole)
            p.stroke(Shapes.line(Vec2(70,165),Vec2(375,78)),look.fill,7,0.62)
            p.stroke([.move(Vec2(0,42)), .quad(control: Vec2(304,325), to: Vec2(830,-5))], pole, 6, 0.94)
            p.rectangle(1662,240,22,floor-240,pole)
            p.rectangle(1662,258,4,floor-258,look.key,0.55)
            p.stroke([.move(Vec2(1672,359)), .quad(control: Vec2(1672,235), to: Vec2(1481,238))],pole,15)
            p.glow(1488,246,262,222,look.key,0.51)
            p.paint(Shapes.polygon([Vec2(1442,254),Vec2(1531,254),Vec2(1856,floor),Vec2(1096,floor)]),
                    look.key,0.35,ramp([(0,look.key+"B4"),(1,look.key+"00")]))
            p.paint(Shapes.ellipse(center: Vec2(1488,247), rx: 65, ry: 17),pole)
            p.paint(Shapes.ellipse(center: Vec2(1488,257), rx: 54, ry: 8),"#FFE8BA")
            p.glow(1488,257,112,49,look.key,0.75)
            p.glow(1488,257,90,19,"#FFF3BF",0.85)
            p.glow(1488,floor,316,90,look.key,0.57)
            p.glow(280,floor-220,300,210,look.fill,0.36)
            p.rectangle(224, 374, 54, 238, "#09142A")
            for i in 0..<4 { p.rectangle(233,388+Double(i)*58,33,36,look.fill,0.88) }
            p.glow(251,488,93,221,look.fill,0.55)
        }
        p.gradient(Rect(minX: -2,minY: floor,maxX: 1922,maxY: 1082),
                   [(0,"#233A52"),(0.14,"#142841"),(1,"#050F20")])
        p.rectangle(-2,floor,1924,3,look.fill,0.5)
        var rng = SeededRandom(seed: 769)
        for (x,hue) in [(240.0,look.fill),(575,"#638DAB"),(1165,look.fill),(1484,look.key),(1750,look.key)] {
            p.glow(x,floor+81,150,175,hue,look.roof ? 0.19 : 0.36)
            var d: [PathCommand] = []
            for _ in 0..<(look.roof ? 6 : 21) {
                let y = rng.range(floor,1080), x0 = x + rng.range(-74,41)
                d += Shapes.rect(Rect(minX:x0,minY:y,maxX:x0+rng.range(12,116),maxY:y+rng.range(1.6,5)))
            }
            p.paint(d,hue,look.roof ? 0.13 : 0.35)
        }
        p.glow(958,957,406,70,"#8DACC9",0.24)
        for x in stride(from: 0.0, through: 1920.0, by: 384.0) {
            p.stroke(Shapes.line(Vec2(930+(x-930)*0.58,floor),Vec2(x,1084)),pole,3,0.54)
        }
    }
}

private extension CinemaLighting {
    static func stars(_ p: inout Plate, count: Int, seed: Int, bottom: Double) {
        var rng = SeededRandom(seed: seed)
        var sky = [[PathCommand]](repeating: [], count: 3)
        for j in 0..<count {
            let x = rng.range(5,1915), y = rng.range(3,bottom), r = rng.range(0.72, 1.9)
            let color = j % 3
            sky[color] += Shapes.polygon([Vec2(x-r,y), Vec2(x,y-r*1.2), Vec2(x+r,y), Vec2(x,y+r*1.2)])
            if j.isMultiple(of: 19) {
                p.glow(x,y,15,15,"#AFE7FF",0.8)
                p.paint(Shapes.polygon([Vec2(x-6,y),Vec2(x-1,y-1),Vec2(x,y-10),Vec2(x+1,y-1),
                                        Vec2(x+6,y),Vec2(x+1,y+1),Vec2(x,y+10),Vec2(x-1,y+1)]),"#FFFBD3",0.95)
            }
        }
        for (i,color) in ["#B7D2FF","#FFE4BC","#FFFFFF"].enumerated() { p.paint(sky[i],color,0.74) }
    }

    static func cosmos(_ p: inout Plate, _ look: Look) {
        p.gradient(gate, [(0,"#030A21"), (0.5,"#25204D"), (0.73,"#71447A"), (1,"#FFA578")])
        p.wash(0.75, 0.26, 0.54, "#235ABD", 0.57)
        p.wash(0.6, 0.72, 0.32, look.key, 0.71)
        p.wash(0.31, 0.53, 0.37, "#9C478A", 0.67)
        stars(&p, count: 238, seed: 1264, bottom: 818)
        // A sunlit limb and a ring crossing in front of the planet.
        let c = Vec2(378,323)
        p.glow(c.x,c.y,340,340,"#6AB8FF",0.65)
        let back: [PathCommand] = [.move(Vec2(76,490)),.cubic(c1: Vec2(-4,408),c2:Vec2(695,67),to:Vec2(690,162))]
        p.stroke(back,"#B5C3EF",9,0.52)
        p.paint(Shapes.circle(center:c,r:206),"#465BB6",1,
                ramp([(0,"#080C24"), (0.66,"#151843"), (0.85,"#3F4A90"), (0.965,"#AFD9FF"), (1,"#FFF7DD")],
                     from:Vec2(0.34,0.49),radius:0.66))
        let arc: [PathCommand] = [.move(Vec2(76,490)),.cubic(c1:Vec2(134,536),c2:Vec2(669,257),to:Vec2(690,162))]
        p.stroke(arc,"#C7ACDF",17,0.38)
        p.stroke(arc,"#FFE8C7",4,0.9)
        p.stroke(VectorArt.transformed(arc,by:.translation(Vec2(0,17))),"#FFCBBD",2,0.7)
        p.glow(555,229,94,75,"#FFD2A9",0.68)
        p.glow(555,229,158,5,"#FFF8EF",0.98)
        p.glow(555,229,24,26,"#FFFFFF",0.92)
        p.paint(Shapes.circle(center:Vec2(555,229),r:4),"#FFFFFF")
    }

    static func lunarGround(_ p: inout Plate, _ look: Look) {
        let edge: [PathCommand] = [.move(Vec2(-4,918)),.quad(control:Vec2(1050,579),to:Vec2(1924,930))]
        p.glow(1245,749,633,173,look.key,0.82)
        p.stroke(edge,"#FFB688",41,0.18)
        p.stroke(edge,"#FFDA98",14,0.43)
        p.stroke(edge,"#FFF6CF",5,0.91)
        p.paint(edge + [.line(Vec2(1924,1084)), .line(Vec2(-4,1084)),.close], "#221B45",1,
                ramp([(0,"#FFBB86"), (0.33,"#DD8C82"), (0.42,"#855C82"), (0.65,"#483764"), (1,"#160F32")]))
        var rng = SeededRandom(seed: 193)
        for _ in 0..<23 {
            let x = rng.range(10,1910), y = rng.range(923,1090)
            let w = rng.range(18,125), h = w * 0.12
            p.paint(Shapes.ellipse(center:Vec2(x,y-2),rx:w,ry:h), "#F5AF94",0.17)
            p.paint(Shapes.ellipse(center:Vec2(x,y+2),rx:w,ry:h), "#251A41",0.45)
        }
        p.glow(964,953,505,72,look.key,0.19)
    }

    static func settingLight(_ p: inout Plate, _ look: Look) {
        let window = ["living_room", "classroom"].contains(look.id)
        let leaves = look.id == "forest"
        if window || leaves || look.id == "stage" {
            for x in [200.0,306,510] {
                let w = x == 306 ? 178.0 : 63.0
                let shaft = Shapes.polygon([Vec2(x,0),Vec2(x+w,0),Vec2(x+800+w*2,958),Vec2(x+800,958)])
                p.paint(shaft,look.key,leaves ? 0.24 : 0.14,ramp([(0,look.key+"CC"),(1,look.key+"00")]))
            }
        }
        p.glow(1010,949,641,86,look.key,0.29)
        p.glow(998,492,535,410,look.key,0.12)
    }

    static func foreground(_ p: inout Plate, _ look: Look) {
        // A neutral centre keeps faces, skin tones and the story light clear. The near
        // layer is below all captions and has its own independently editable lens drift.
        p.paint(Shapes.rect(gate),"#030E24",look.night ? 0.69 : 0.56,
                ramp([(0,"#07122F00"),(0.43,"#07122F00"),(0.72,"#05153148"),(1,"#020919E4")],
                     from:Vec2(0.50,0.47),radius:0.65))
        p.gradient(gate, [(0,"#0B102A4C"),(0.23,"#0B102A00"),(0.73,"#03112C00"),(1,"#00081875")])
        // Soft practical highlights at the very edge; their strongest cores stay off-axis.
        if look.urban || look.id == "stage" || look.id == "candy" {
            for (x,y,r) in [(98.0, 706.0, 62.0),(46,757,104),(158,671,31),(1802,812,58),(1891,736,68),(1863,541,25)] {
                let color = x < 960 ? look.fill : look.key
                p.glow(x,y,r*1.6,r*1.6,color,0.23)
                p.paint(Shapes.circle(center:Vec2(x,y),r:r),color,0.18,
                        ramp([(0,color+"5E"),(0.72,color+"A3"),(0.84,color+"D6"),(1,color+"00")],
                             from:Vec2(0.5,0.5),radius:0.5))
            }
        } else {
            p.glow(109,821,286,212,look.fill,0.15)
            p.glow(1803,115,236,204,look.key,0.15)
        }
    }

    /// Preserve the character's original rig, parent hierarchy, skin, switch layers and
    /// animation. Only paint the original geometry; the same physical design crosses cuts.
    static func finishCast(_ p: inout Project) {
        for i in p.layers.indices {
            let layer = p.layers[i]
            guard var art = layer.art, layer.kind == .vector else { continue }
            if layer.tags.contains("story-light"), art.shapes.count >= 3 {
                for j in 0...1 {
                    art.shapes[j].gradient = ramp([(0,"#FFFBB2"),(0.58,"#FFB948"),(1,"#FD8B1F00")],
                                                  from:Vec2(0.5,0.5),radius:0.5)
                    art.shapes[j].opacity = j == 0 ? 0.5 : 0.71
                }
                art.shapes[2].gradient = ramp([(0,"#FFFEE4"),(0.32,"#FFF695"),(1,"#FF9F26")])
            } else if layer.tags.contains("shadow"), !art.shapes.isEmpty {
                art.shapes[0].gradient = ramp([(0,"#05071D"),(0.43,"#041023C0"),(1,"#010F2100")],
                                              from:Vec2(0.5,0.5),radius:0.5)
                art.shapes[0].opacity = 0.70
            } else if !layer.boundBoneIDs.isEmpty {
                for j in art.shapes.indices {
                    let col = art.shapes[j].fillHex
                    guard art.shapes[j].gradient == nil, art.shapes[j].commands.count > 2,
                          HexColor.parse(col).a > 0.95 else { continue }
                    if col == "#5AC8FA" {
                        art.shapes[j].gradient = ramp([(0,"#F1FAFF"),(0.48,"#8EFBFF"),(1,"#4CC6EB")])
                    } else if col == "#0A84FF" {
                        art.shapes[j].gradient = ramp([(0,"#FFF1A9"),(0.5,"#FFBD59"),(1,"#E67741")])
                    } else if col == "#4A4A4F" || col == "#5C5C63" {
                        art.shapes[j].gradient = ramp([(0,"#273E58"), (0.78,"#09152C"),(1,"#334A68")],
                                                      from:Vec2(0.46,0.21),radius:0.9)
                    } else if ["body","head","leg","arm","tail"].contains(where: { layer.tags.contains($0) }) {
                        let shade = HexColor.mix(col, "#17315D", 0.52)
                        let lit = HexColor.mix(col, "#FFEAC1", 0.56)
                        art.shapes[j].gradient = ramp([(0,"#A3E3F7"),(0.10,shade),(0.48,col),(0.87,lit),(1,"#FFEABD")],
                                                      from: Vec2(0.03,0.65),to: Vec2(0.97,0.32))
                        if art.shapes[j].strokeHex != nil { art.shapes[j].strokeHex = "#223B58" }
                    }
                }
            } else { continue }
            p.layers[i].art = art
        }
    }
}
