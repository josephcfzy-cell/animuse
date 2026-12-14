import Foundation

/// Practical details for the factory characters. Everything is ordinary
/// editable vector art, following the existing hips/spine/head rig. The visor and
/// hands retain their original switches. There are no textures or shader tricks.
enum CinemaHeroDetail {
    static func finish(_ p: inout Project) {
        guard !p.layers.contains(where: { $0.tags.contains("cinema-collar") || $0.tags.contains("cinema-scarf") }),
              let hips = p.bones.first(where: { $0.tags.contains("root") }),
              let spine = p.bones.first(where: { $0.name == "spine" }),
              let head = p.bones.first(where: { $0.name == "head" }),
              let body = p.layers.first(where: { $0.name == "body" }),
              let shell = p.layers.first(where: { $0.name == "head" }) else { return }
        let s = hips.length / 70
        guard s.isFinite, s > 0 else { return }
        let map = AffineTransform.translation(hips.head) * AffineTransform.scale(s, s)
        let dark = "#112337", brass = "#F4B060", ice = "#B1E6FC"
        func shape(_ path: [PathCommand], _ color: String, stroke: String? = nil,
                   width: Double = 0, alpha: Double = 1, gradient: Gradient? = nil) -> VectorShape {
            VectorShape(fillHex: color, strokeHex: stroke, strokeWidth: width * s,
                        commands: VectorArt.transformed(path, by: map), opacity: alpha, gradient: gradient)
        }
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> [PathCommand] {
            Shapes.roundedRect(Rect(minX: x, minY: y, maxX: x+w, maxY: y+h), radius: r)
        }
        func detail(_ name: String, _ tag: String, _ order: Int, _ art: [VectorShape], _ bone: Bone) -> Layer {
            let a = VectorArt(shapes: art)
            return Layer(name: name, kind: .vector, order: order, art: a, pivot: a.bounds.center,
                         bounds: a.bounds, boundBoneIDs: [bone.id], bindingMode: .rigid,
                         tags: ["cinema-detail", tag])
        }
        // The cat and blob have an elliptical torso. Bridge its 30-unit gap
        // under the chin with soft fabric, not the robot's telescoping collar.
        if body.art?.shapes.first?.commands.count == 6,
           body.art?.shapes.dropFirst().first?.commands.count == 6 {
            let cloth = Gradient(stops: [
                GradientStop(offset:0, hex:"#852D49"), GradientStop(offset:0.6, hex:"#E45350"),
                GradientStop(offset:1, hex:"#FA965E")
            ], start:Vec2(0,0.5), end:Vec2(1,0.5))
            let scarf = [
                shape(box(-22,-193,44,65,15), "#AF3544", stroke:dark, width:2.6, gradient:cloth),
                shape(box(-33,-170,66,34,15), "#D34942", stroke:dark, width:2.6, gradient:cloth),
                shape([.move(Vec2(-26,-155)), .quad(control:Vec2(1,-142), to:Vec2(27,-159))],
                      "#00000000", stroke:"#862840", width:3, alpha:0.72),
                shape(Shapes.circle(center:Vec2(14,-144), r:7), "#F6B949", stroke:"#953930", width:1.5)
            ]
            var fabric = detail("围巾 · 暖光", "cinema-scarf", body.order+1, scarf, spine)
            fabric.tags = ["cinema-scarf"]
            p.layers.append(fabric)
            return
        }
        guard body.art?.shapes.first?.commands.count == 10,
              body.art?.shapes.dropFirst().first?.commands.count == 10,
              shell.art?.shapes.first?.commands.count == 10 else { return }
        let steel = Gradient(stops: [
            GradientStop(offset: 0, hex: "#182940"), GradientStop(offset: 0.23, hex: "#7093A7"),
            GradientStop(offset: 0.46, hex: "#435370"), GradientStop(offset: 0.80, hex: "#15263C"),
            GradientStop(offset: 1, hex: "#C6925B")
        ], start: Vec2(0,0.5), end: Vec2(1,0.5))

        // Telescoping stack overlaps both shells underneath their edges. Its
        // lower portion follows the spine and stays anchored when the head nods.
        var collar = [shape(box(-15,-196,30,64,6), dark, stroke:dark, width:2, gradient:steel)]
        for y in [-173.0, -164.0, -155.0] {
            collar.append(shape(box(-18,y,36,5,2.5), dark, stroke:dark, width:1.6, gradient:steel))
        }
        collar.append(shape(box(-23,-150,46,17,5), dark, stroke:dark, width:1.6, gradient:steel))
        collar.append(shape(box(-20,-149,40,2,1), brass, alpha:0.85))
        p.layers.append(detail("颈部 · 伸缩节", "cinema-collar", body.order-1, collar, spine))

        var hinge: [VectorShape] = []
        for side in [-1.0, 1.0] {
            hinge.append(shape(box(side * 62-10,-258,20,44,9), dark, stroke:dark, width:2, gradient:steel))
            hinge.append(shape(box(side * 68-1.5,-248,3,24,1.5), brass))
        }
        p.layers.append(detail("耳机 · 接收器", "cinema-receiver", shell.order-1, hinge, head))

        var etching = [
            shape(box(-58,-285,116,104,18), "#00000000", stroke:"#FFFFFF", width:1.25, alpha:0.34),
            shape(box(-53,-277,106,66,15), "#00000000", stroke:ice, width:1.1, alpha:0.55),
            shape(Shapes.polygon([Vec2(-26,-274),Vec2(-12,-274),Vec2(-42,-216),
                                  Vec2(-48,-222)]), "#FFFFFF", alpha:0.07),
            shape(box(-11,-295,22,6,2), dark, gradient:steel),
            shape(Shapes.circle(center:Vec2(-2.7,-327.4),r:2.4), "#FFF9DC", alpha:0.90)
        ]
        for side in [-1.0, 1.0] {
            for j in 0..<3 {
                let x = side * (32 + 4 * Double(j))
                etching.append(shape(box(x-0.75,-200,1.5,7,0.75), dark, alpha:0.65))
            }
        }
        p.layers.append(detail("面甲 · 反光与散热孔", "cinema-plate", shell.order+1, etching, head))

        // Preserve the same smooth binding and bounds as the chest panel.
        if let index = p.layers.firstIndex(where: { $0.id == body.id }) {
            var lines = [
                shape(box(-39,-121,78,104,12), "#00000000", stroke:dark, width:1.5, alpha:0.55),
                shape(Shapes.circle(center:Vec2(0,-70),r:19), "#00000000", stroke:ice, width:1.4, alpha:0.45),
                shape(Shapes.arc(center:Vec2(0,-70),rx:23,ry:23,startDeg:215,endDeg:309),
                      "#00000000", stroke:brass, width:2.5),
                shape(box(-15,-35,30,2,1), ice, alpha:0.45)
            ]
            for side in [-1.0,1.0] {
                lines.append(shape(Shapes.circle(center:Vec2(48*side,-123),r:2.8), dark, alpha:0.6))
                lines.append(shape(box(48*side-1,-125,2,3,1), "#FFFFFF", alpha:0.6))
            }
            p.layers[index].art?.shapes.append(contentsOf: lines)
        }
    }
}
