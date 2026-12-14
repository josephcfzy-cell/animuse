import Foundation

enum Fixture {
    static let rate = 24
    static let duration = 4.0
    static let sourceID = "Observatory-Master"

    static func project(_ name: String) -> Project {
        var p = Project(name: name)
        p.canvasWidth = 960; p.canvasHeight = 540; p.fps = rate; p.duration = duration
        p.transparentBackground = false; p.backgroundHex = "#0A1429"
        return p
    }

    static func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: String, corner: Double = 0) -> VectorShape {
        let r = Rect(minX: x, minY: y, maxX: x + w, maxY: y + h)
        return VectorShape(fillHex: color, commands: corner == 0 ? Shapes.rect(r) : Shapes.roundedRect(r, radius: corner))
    }
    static func circle(_ x: Double, _ y: Double, _ r: Double, _ color: String) -> VectorShape {
        VectorShape(fillHex: color, commands: Shapes.circle(center: Vec2(x, y), r: r))
    }
    static func poly(_ pts: [Vec2], _ color: String) -> VectorShape {
        VectorShape(fillHex: color, commands: Shapes.polygon(pts))
    }
    static func line(_ a: Vec2, _ b: Vec2, _ width: Double, _ color: String) -> VectorShape {
        VectorShape(fillHex: color, commands: Shapes.capsule(from: a, to: b, width: width))
    }
    static func layer(_ name: String, _ shapes: [VectorShape], depth: Double, order: Int,
                      bone: Bone? = nil, pivot: Vec2 = .zero) -> Layer {
        let art = VectorArt(shapes: shapes)
        var l = Layer(name: name, kind: .vector, order: order, art: art, pivot: pivot, bounds: art.bounds,
                      boundBoneIDs: bone.map { [$0.id] } ?? [], bindingMode: .rigid)
        l.planeDistance = depth
        return l
    }

    static func building() -> (Project, UUID) {
        var p = project("共享星台 · 母版")
        var sky = rect(-65, -62, 1090, 655, "#141D39")
        sky.gradient = Gradient(stops: [GradientStop(offset: 0, hex: "#102342"), GradientStop(offset: 0.58, hex: "#38486A"),
                                        GradientStop(offset: 1, hex: "#A8616F")], start: Vec2(0.47, 0), end: Vec2(0.51, 1))
        var random = SeededRandom(seed: 2718)
        let points = (0..<128).map { _ in
            circle(random.range(-15, 975), random.range(-15, 302), random.range(0.3, 1.4),
                   ["#FFF1D9", "#C9DBF4", "#657C9F"][Int(random.range(0, 3))])
        }
        p.layers.append(layer("远空与星群", [sky] + points + [
            circle(753, 129, 49, "#E8C3A4"),
            circle(772, 108, 41, "#7F718C")
        ], depth: 30, order: 0))

        let leftTop = [Vec2(-45, 278), Vec2(78, 204), Vec2(171, 231), Vec2(238, 157), Vec2(317, 228), Vec2(410, 239),
                       Vec2(468, 207), Vec2(510, 234), Vec2(602, 254), Vec2(698, 228), Vec2(830, 296), Vec2(1007, 211), Vec2(1007, 600), Vec2(-45, 600)]
        p.layers.append(layer("远山轮廓", [poly(leftTop, "#303858"),
            poly([Vec2(-30, 348), Vec2(240, 252), Vec2(400, 314), Vec2(582, 274), Vec2(967, 343), Vec2(1015, 565), Vec2(-30, 580)], "#212E49")
        ], depth: 22, order: 1))
        var material = [rect(-45, 421, 1040, 180, "#18203C")]
        for x in stride(from: -28.0, to: 1020.0, by: 42.0) {
            material.append(line(Vec2(490 + (x-490)*0.54, 441), Vec2(x, 586), 1.4, "#303C57"))
        }
        for y in [455.0, 480, 512, 550] {
            material.append(line(Vec2(-45, y), Vec2(1000, y), 1, "#283750"))
        }
        p.layers.append(layer("平台地面", material, depth: 14, order: 2))

        let observatory: [VectorShape] = [
            rect(635, 263, 223, 153, "#111B35", corner: 14),
            rect(647, 257, 201, 126, "#435376", corner: 20),
            rect(658, 271, 176, 104, "#223855", corner: 16),
            rect(663, 296, 155, 60, "#384C69", corner: 10),
            rect(682, 306, 115, 40, "#162942", corner: 10),
            rect(715, 108, 118, 140, "#2B3B5B", corner: 24),
            rect(731, 126, 86, 112, "#6C7892", corner: 18),
            rect(738, 140, 71, 66, "#132840", corner: 12),
            rect(744, 213, 58, 13, "#1D3452", corner: 5),
            rect(744, 99, 61, 11, "#536581", corner: 5),
            line(Vec2(778, 102), Vec2(778, 80), 3, "#A89DA9"),
            circle(778, 80, 6, "#F5AB9B"),
            line(Vec2(663, 371), Vec2(805, 371), 3, "#5E6F8C"),
            line(Vec2(667, 279), Vec2(812, 279), 3, "#7B829A")
        ]
        p.layers.append(layer("星台结构", observatory, depth: 16, order: 3))
        let indicator = layer("母版指示灯",
                              [rect(746, 149, 55, 48, "#F08D93", corner: 10),
                               rect(753, 157, 41, 10, "#F5D2C8", corner: 4),
                               rect(753, 178, 24, 6, "#B44974", corner: 3),
                               circle(763, 219, 2.5, "#D7EfED"),
                               circle(775, 219, 2.5, "#D7EFED")], depth: 16, order: 4)
        p.layers.append(indicator)
        return (p, indicator.id)
    }

    static func paintActor(_ p: inout Project) throws -> (Layer, Layer, UUID) {
        let x = 390.0, y = 384.0
        var front = Bone(name: "正面·主骨", head: Vec2(x, y), length: 75)
        var profile = Bone(name: "侧面·主骨", head: Vec2(x, y), length: 66)
        var fHand = Bone(name: "正面·提灯臂", parentID: front.id, head: Vec2(27, -21), length: 47, restAngle: 14)
        var pArm = Bone(name: "侧面·上臂", parentID: profile.id, head: Vec2(10, -20), length: 22, restAngle: 33)
        var pHand = Bone(name: "侧面·提灯臂", parentID: pArm.id, head: Vec2(21, 0), length: 36, restAngle: -24)
        front.anim.y.keys = [Keyframe(time: 0, value: 0), Keyframe(time: 1.4, value: -4), Keyframe(time: 4, value: 0)]
        profile.anim.y.keys = [Keyframe(time: 0, value: 0), Keyframe(time: 3.1, value: -5), Keyframe(time: 4, value: 0)]
        fHand.anim.rotation.keys = [Keyframe(time: 0, value: -4), Keyframe(time: 1, value: 14), Keyframe(time: 2, value: -7)]
        pArm.anim.rotation.keys = [Keyframe(time: 1.8, value: 0), Keyframe(time: 2.85, value: -20), Keyframe(time: 4, value: 1)]
        pHand.anim.rotation.keys = [Keyframe(time: 1.8, value: 0), Keyframe(time: 3, value: 12), Keyframe(time: 4, value: 0)]
        p.bones.append(contentsOf: [front, fHand, profile, pArm, pHand])
        let frontArt = [
            rect(x-42, y-172, 84, 166, "#10243B", corner: 34),
            rect(x-36, y-165, 72, 152, "#526A80", corner: 29),
            rect(x-37, y-154, 74, 86, "#A7C0BD", corner: 27),
            rect(x-29, y-143, 58, 62, "#182D44", corner: 20),
            circle(x-13, y-116, 7, "#A0F2ED"), circle(x+13, y-116, 7, "#A0F2ED"),
            line(Vec2(x-10, y-98), Vec2(x+10, y-98), 4, "#438C9C"),
            rect(x-28, y-82, 56, 11, "#EBA56C", corner: 6),
            rect(x-23, y-55, 46, 37, "#273E59", corner: 8),
            line(Vec2(x-28, y-11), Vec2(x-36, y+26), 15, "#71969E"),
            line(Vec2(x+23, y-11), Vec2(x+29, y+26), 15, "#71969E"),
            rect(x-47, y+24, 27, 11, "#132138", corner: 5),
            rect(x+20, y+24, 27, 11, "#132138", corner: 5)
        ]
        let profileArt = [
            rect(x-37, y-166, 75, 161, "#142438", corner: 31),
            rect(x-32, y-159, 67, 155, "#566D83", corner: 27),
            rect(x-28, y-152, 78, 82, "#A7C0BD", corner: 27),
            rect(x+4, y-139, 51, 62, "#172B40", corner: 19),
            circle(x+31, y-113, 9, "#B1FBED"),
            circle(x-18, y-113, 10, "#2C566E"),
            circle(x-18, y-113, 4, "#C9C89F"),
            rect(x-32, y-79, 67, 12, "#EBA56C", corner: 5),
            poly([Vec2(x-31,y-77),Vec2(x-57,y-73),Vec2(x-75,y-60),Vec2(x-42,y-64),Vec2(x-19,y-67)], "#BF765F"),
            line(Vec2(x-7,y-10), Vec2(x-4,y+26), 19, "#587D8E"),
            rect(x-11, y+24, 35, 11, "#132138", corner: 5),
            line(Vec2(x+12,y-13), Vec2(x+23,y+26), 13, "#90A8A4"),
            rect(x+18,y+24,31,11,"#16263A",corner:5)
        ]
        let frontLayer = layer("正面画稿", frontArt, depth: 10, order: 8, bone: front)
        let profileLayer = layer("侧面画稿", profileArt, depth: 10, order: 8, bone: profile)
        func lamp(_ cx: Double, _ cy: Double, bone: Bone, title: String) -> Layer {
            layer(title, [line(Vec2(cx-43,cy-14),Vec2(cx-9,cy+7),14,"#879DA1"),
                          rect(cx-13,cy-4,33,44,"#1B2E47",corner:6),
                          rect(cx-9,cy+2,25,32,"#EFBD83",corner:4),
                          rect(cx-6,cy+5,4,23,"#F6E2A6",corner:2),
                          line(Vec2(cx-10,cy-2),Vec2(cx+15,cy-2),3,"#A9988D")
            ], depth: 10, order: 9, bone: bone)
        }
        p.layers.append(contentsOf: [frontLayer, profileLayer, lamp(x+82, y-16, bone: fHand, title: "正面提灯"),
                                     lamp(x+62, y-29, bone: pHand, title: "侧面提灯")])
        let set = try p.addRigSet(name: "星台巡守", roots: [front.id, profile.id])
        return (frontLayer, profileLayer, set)
    }

    static func shot(id: String, source: Project, revised: Project, marker: UUID, changeAt: Double) throws -> Project {
        var p = project(id == "Shot-A" ? "星台 · A · 近远景拉焦" : "星台 · B · 整套骨架换角")
        let linked = try LinkedScenes.attach(source: source, sourceID: sourceID, sourceLayerID: nil, hostID: id, to: &p)
        let groupID = p.linkedScenes!.first!.groupID
        let handle = p.layers.first { $0.name == "母版指示灯" }!.id
        let folder = p.layerIndex(groupID)!
        p.layers[folder].anim.x.setKey(time: 0, value: id == "Shot-A" ? 0 : 16)
        try LinkedScenes.refresh(linked, source: revised, hostID: id, in: &p)
        precondition(p.layer(handle)?.art?.shapes.first?.fillHex == "#80EADA" &&
                     p.layer(groupID)?.anim.x.value(at: 0) == (id == "Shot-A" ? 0 : 16))
        precondition(revised.layer(marker)?.art?.shapes.first?.fillHex == "#80EADA")
        let (frontal, side, rigSet) = try paintActor(&p)
        let root = side.boundBoneIDs[0]
        try p.switchRig(id: rigSet, rootID: root, at: changeAt)

        let foreground = [
            rect(67, 393, 129, 202, "#0C162B", corner: 14),
            rect(75, 389, 122, 169, "#23354F", corner: 13),
            rect(76, 385, 122, 19, "#6D8192", corner: 7),
            rect(84, 405, 86, 42, "#122542", corner: 8),
            rect(93, 413, 68, 13, "#F0AC72", corner: 4),
            rect(93, 431, 43, 6, "#9B6675", corner: 3),
            circle(147, 457, 4, "#D1E3CD"),
            circle(160, 457, 3, "#8DBCA8"),
            rect(811, 426, 123, 125, "#131F35", corner: 7),
            rect(804, 421, 140, 12, "#556981", corner: 4),
            rect(833, 443, 42, 13, "#DE9D76", corner: 5),
            rect(-45, 528, 1050, 50, "#102037")
        ]
        p.layers.append(layer("近镜栏杆", foreground, depth: 5, order: 12))
        var lens = MultiplaneCamera(aperture: 22, perspective: 0.17)
        let focus: [(Double, Double)] = id == "Shot-A" ? [(0,5),(0.5,5),(2.65,16),(3.95,16)] : [(0,16),(0.5,16),(2.5,10),(3.9,10)]
        for (time, distance) in focus { lens.focus.setKey(time: time, value: distance) }
        p.camera.multiplane = lens
        p.camera.x.setKey(time: 0, value: 480)
        p.camera.x.setKey(time: 4, value: id == "Shot-A" ? 494 : 485)
        p.camera.y.setKey(time: 0, value: 270)
        p.camera.zoom.setKey(time: 0, value: 1)
        p.camera.zoom.setKey(time: 4, value: id == "Shot-A" ? 1.04 : 1.11)
        p.markers = [Marker(time: 0, name: "入点"), Marker(time: changeAt, name: "整套骨架切换")]
        let a = Pose(project: p, time: changeAt - 1 / Double(rate))
        let b = Pose(project: p, time: changeAt)
        precondition(a.isVisible(frontal) && !a.isVisible(side) && !b.isVisible(frontal) && b.isVisible(side))
        precondition(a.depthPlanes?[handle]?.distance == 16)
        let near = p.layers.first { $0.name == "近镜栏杆" }!.id
        let before = Pose(project: p, time: 0.3)
        let after = Pose(project: p, time: 3.2)
        if id == "Shot-A" {
            precondition(before.depthPlanes?[near]?.sigma == 0 && (before.depthPlanes?[handle]?.sigma ?? 0) > 1)
            precondition(after.depthPlanes?[handle]?.sigma == 0 && (after.depthPlanes?[near]?.sigma ?? 0) > 1)
        } else {
            precondition(before.depthPlanes?[handle]?.sigma == 0 && (before.depthPlanes?[frontal.id]?.sigma ?? 0) > 1)
            precondition(after.depthPlanes?[side.id]?.sigma == 0 && (after.depthPlanes?[handle]?.sigma ?? 0) > 1)
        }
        return p
    }

    static func deliver(_ input: Project, tag: String, output: URL) throws {
        var project = input
        let wav = output.appendingPathComponent(tag + ".wav")
        let sr = 48_000
        var data = [Float]()
        data.reserveCapacity(Int(duration * Double(sr)) * 2)
        for i in 0..<Int(duration * Double(sr)) {
            let t = Double(i) / Double(sr)
            let a = max(0, min(1, min(t, duration-t) / 0.17))
            let phase = tag == "Shot-A" ? 0.3 : 0.9
            let harmony = (sin(t * 2 * .pi * 110) * 0.041 + sin(t * 2 * .pi * 164.81 + phase) * 0.024) * a
            let bellT = max(0, t - (tag == "Shot-A" ? 2 : 1.5))
            let bell = bellT > 0 ? sin(bellT * 2 * .pi * 659.26) * min(1, bellT / 0.05) * exp(-4.5 * bellT) * 0.063 * a : 0
            data.append(Float(harmony + bell))
            data.append(Float(harmony * 0.88 + bell * 0.91))
        }
        try VoiceSamples.writeWAV(wav, samples: data, sampleRate: Double(sr), channels: 2)
        project.audio = AudioTrack(fileName: wav.lastPathComponent, displayName: "合片验证 · 合成提示音", duration: duration)
        let pack = output.appendingPathComponent(tag + ".animuse-pack")
        try ProjectPack.save(project, audioURL: wav, to: pack)
        let (loaded, raw, name) = try ProjectPack.load(Data(contentsOf: pack))
        precondition(loaded == project && name == wav.lastPathComponent && raw == (try? Data(contentsOf: wav)))
        let preview = HTMExport.encode(project: loaded, audio: raw, audioMime: "audio/wav", options: .init(fps: rate, loops: false))
        try preview.write(to: output.appendingPathComponent(tag + ".preview.html"), atomically: true, encoding: .utf8)
    }
}

guard CommandLine.arguments.count == 2 else { fatalError("Provide output directory") }
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let (source, indicator) = Fixture.building()
var revised = source
var lamp = revised.layers[revised.layerIndex(indicator)!].art!
lamp.shapes[0].fillHex = "#80EADA"
lamp.shapes[1].fillHex = "#DCFFF0"
lamp.shapes[2].fillHex = "#27878B"
revised.layers[revised.layerIndex(indicator)!].art = lamp
let json = JSONEncoder()
json.outputFormatting = [.prettyPrinted, .sortedKeys]
try json.encode(revised).write(to: output.appendingPathComponent("Observatory-Master.animuse"), options: .atomic)
try Fixture.deliver(Fixture.shot(id: "Shot-A", source: source, revised: revised, marker: indicator, changeAt: 2), tag: "Shot-A", output: output)
try Fixture.deliver(Fixture.shot(id: "Shot-B", source: source, revised: revised, marker: indicator, changeAt: 1.5), tag: "Shot-B", output: output)
print("PASS parity scene: stable linked update + wrapper edit, keyed whole-rig switching, lens rack focus, 2 rounds packed and reopened with 48 kHz stereo")
