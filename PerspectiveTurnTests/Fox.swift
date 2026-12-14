import Foundation

/// An original two-view character fixture. Only the frontal and profile
/// drawings below are authored. Both perspective arcs, all point poses and
/// the change in visibility of the far eye are produced by the editor.
func makeFoxTurn() throws -> Project {
    var project = Project(name: "月下信使 · 可编辑透视转身")
    project.fps = 24; project.duration = 3
    project.canvasWidth = 640; project.canvasHeight = 480
    project.transparentBackground = false; project.backgroundHex = "#10202F"
    let dark = "#192334", rust = "#A64232", orange = "#EE6937", white = "#FFF0C9", gold = "#FBC760"
    let deep = "#163948"
    func oval(_ color: String, _ x: Double, _ y: Double, _ rx: Double, _ ry: Double,
              _ border: String? = nil, _ width: Double = 0) -> VectorShape {
        VectorShape(fillHex: color, strokeHex: border, strokeWidth: width,
                    commands: Shapes.ellipse(center: Vec2(x,y), rx: rx, ry: ry))
    }
    func shape(_ color: String, _ points: [Double], _ border: String? = nil,
               _ width: Double = 0, _ tension: Double = 0.48) -> VectorShape {
        let coordinates = stride(from: 0, to: points.count, by: 2).map { Vec2(points[$0], points[$0+1]) }
        let commands = tension == 0 ? Shapes.polygon(coordinates)
            : PathBuilder.smoothPath(coordinates, closed: true, tension: tension)
        return VectorShape(fillHex: color, strokeHex: border, strokeWidth: width, commands: commands)
    }
    func disc(_ x: Double, _ y: Double, _ r: Double, _ color: String) -> VectorShape {
        oval(color, x, y, r, r)
    }
    func sparkle(_ x: Double, _ y: Double, _ r: Double) -> VectorShape {
        shape(white, [x-r,y, x-r/5,y-r/5, x,y-r*1.5, x+r/5,y-r/5, x+r,y,
                      x+r/5,y+r/5, x,y+r*1.5, x-r/5,y+r/5], nil, 0, 0)
    }
    var sky: [VectorShape] = []
    for (i, shade) in ["#132938","#153445","#1C4251","#225364","#2F6974"].enumerated() {
        sky.append(disc(320, 232, 363 - Double(i)*38, shade))
    }
    sky.append(oval("#2F6974", 320, 232, 184, 184, "#A6CBAC", 1.7))
    sky.append(oval("#EBA760", 320, 232, 169, 169, "#F5CE88", 2.5))
    sky.append(disc(320, 216, 152, "#F8C574"))
    sky.append(disc(320, 209, 138, "#FFE49A"))
    for i in 0..<60 {
        let a = Double(i) * Double.pi / 30
        let r = 190.0 + (i % 5 == 0 ? 5.0 : 0)
        sky.append(disc(320 + cos(a) * r, 232 + sin(a) * r, i % 5 == 0 ? 2.5 : 1, "#E3DCA0"))
    }
    var stars = SeededRandom(seed: 1933)
    for i in 0..<60 {
        let x = stars.range(14,626), y = stars.range(16,420)
        if Vec2(x,y).distance(to: Vec2(320,232)) < 203 { continue }
        sky.append(i % 7 == 0 ? sparkle(x,y,stars.range(3,6)) : disc(x,y,stars.range(0.6,1.75), "#9CD5C2"))
    }
    sky.append(shape("#193D4F", [-30,376, 10,321, 62,360, 131,322, 263,411, 401,374, 541,316, 586,345, 654,292, 672,498,-20,498],nil,0,0))
    sky.append(shape("#112A3B", [-30,395, 22,347, 110,423, 156,384, 233,440, 401,396, 521,378, 563,404, 656,335, 676,510,-20,498],nil,0,0))
    for i in 0..<38 {
        let x = Double(i) * 19 - 18
        if (203...437).contains(x) { continue }
        let y = stars.range(339,429)
        sky.append(shape("#0B1D2C", [x-22,482, x-23,y+77, x-13,y+80, x-17,y+48, x-8,y+50, x,y, x+10,y+56, x+6,y+54, x+19,y+88, x+12,y+86, x+25,490],nil,0,0))
    }
    let background = VectorArt(shapes: sky)
    project.layers.append(Layer(name: "夜空 · 山林", kind: .vector, order: -200, art: background, bounds: background.bounds))
    let front = Bone(name: "正面", head: Vec2(320,233), length: 51)
    let side = Bone(name: "右侧", head: Vec2(320,233), length: 51)
    project.bones = [front, side]
    for profile in [false,true] {
        let bone = profile ? side : front
        func part(_ name: String, _ index: Int, _ shapes: [VectorShape]) {
            let art = VectorArt(shapes: shapes)
            let layer = Layer(name: profile ? "右侧 · " + name : name, kind: .vector,
                              order: index, art: art, bounds: art.bounds,
                              boundBoneIDs: [bone.id], bindingMode: .rigid)
            project.layers.append(layer)
        }
        func path(_ color: String, _ a: [Double], _ b: [Double], _ border: String? = nil, _ width: Double = 0, _ tension: Double = 0.48) -> VectorShape {
            shape(color, profile ? b : a, border, width, tension)
        }
        part("风巾", 1, [
            path("#237E8D", [278,344, 207,364, 126,335, 78,345, 113,390, 100,402, 162,403, 227,391],
                 [302,330, 222,331, 155,279, 81,290, 113,331, 94,346, 171,345, 232,372],dark,5),
            path("#55C5B9", [245,370, 209,374, 135,348, 95,350, 134,359, 195,384],
                 [270,348, 218,340, 146,290, 101,293, 144,302, 212,350])
        ])
        part("斗篷", 2, [
            path("#163340", [153,499, 189,415, 245,358, 309,332, 381,351, 443,413, 480,500],
                 [166,499, 196,416, 258,355, 333,335, 384,361, 414,425, 442,501],dark,6),
            path("#204A57", [162,488, 202,415, 274,363, 327,393, 284,422, 246,496],
                 [183,488, 211,411, 264,369, 339,391, 290,420, 268,496]),
            path("#366F76", [172,471, 206,409, 258,379, 227,425],
                 [190,472, 221,408, 271,384, 237,430]),
            path("#F4B357", [274,370, 293,408, 317,441, 325,441, 352,410, 377,370, 363,378, 322,429, 288,379],
                 [343,368, 365,407, 396,447, 401,445, 399,403, 389,369, 388,378, 393,430, 350,374])
        ])
        part("领巾", 4, [
            path("#24868F", [228,276, 253,277, 321,305, 387,279, 412,282, 426,335, 396,368, 313,392, 241,364, 214,327],
                 [229,276, 260,275, 328,305, 383,282, 399,285, 409,329, 402,367, 373,391, 247,362, 219,320],dark,6),
            path("#5BC6BB", [226,306, 264,338, 334,359, 393,331, 417,305, 398,341, 329,371, 255,346],
                 [230,298, 268,323, 357,352, 391,334, 401,312, 397,339, 361,364, 263,331]),
            path("#11596C", [224,326, 269,355, 321,368, 409,337, 386,360, 318,384, 258,361],
                 [225,320, 272,339, 356,363, 404,335, 392,361, 362,381, 267,352])
        ])
        let jewel = profile ? 391.0 : 320.0
        part("星芒扣", 6, [oval(gold,jewel,375,profile ? 12 : 18,18,dark,4),
                           oval(deep,jewel,375,profile ? 8 : 13,13), sparkle(jewel,375,7)])
        part("远耳", 9, [
            path(rust,[343,131, 415,57, 429,118, 418,203],[274,130, 312,74, 346,115, 368,179],dark,6,0.27),
            path("#612F36",[361,134,404,87,416,123,417,179],[290,133,315,91,336,117,355,174],nil,0,0.24),
            path("#F79C58",[357,152,378,121,389,144,406,125,413,172],[302,150,315,123,326,136,333,121,352,166],nil,0,0.1)
        ])
        part("近耳", 10, [
            path(orange,[217,204, 211,115, 226,52, 303,137],[242,194, 221,127, 228,54, 334,133],dark,6,0.24),
            path("#682F39",[228,178,222,116,234,80,282,134],[249,177,234,122,240,78,308,133],nil,0,0.28),
            path("#FFAD67",[225,174,229,127,244,147,260,121,279,159],[247,177,242,133,263,144,271,119,302,155],nil,0,0.1)
        ])
        part("脸廓", 15, [
            path(orange,[215,161, 269,120, 319,115, 366,123, 409,154, 424,196, 443,251, 393,275, 363,308, 322,322, 285,311, 250,286, 199,255, 216,216],
                 [224,157, 267,124, 322,122, 376,144, 403,173, 416,207, 470,230, 451,259, 395,286, 346,299, 299,302, 258,283, 195,269, 211,219],dark,6,0.56),
            path("#FFA051",[220,162,273,126,321,120,361,126,397,151,347,138,310,136,261,146],
                 [229,160,272,130,321,128,372,148,398,176,357,153,322,148,274,145]),
            path("#C84E35",[207,252,221,214,223,184,248,236,273,274,297,302,257,282],
                 [204,265,218,216,229,183,252,236,278,267,310,295,262,280]),
            path("#FFD985",[301,155,316,161,342,150,320,181],[372,162,383,165,395,163,391,185],nil,0,0.15)
        ])
        part("颊绒", 17, [
            path(white, [201,250, 231,247, 218,227, 261,241, 292,260, 322,259, 355,263, 385,240, 418,225, 411,245, 441,249, 393,281, 353,308, 320,316, 281,305, 252,285],
                 [199,262, 235,250, 225,230, 281,239, 333,259, 372,254, 404,244, 421,229, 440,226, 448,230, 466,233, 446,260, 392,283, 346,296, 301,296, 253,280],nil,0,0.21),
            path("#EDB66F",[211,254,254,275,286,295,322,304,376,288,345,308,313,315,276,302],
                 [209,266,259,271,306,286,352,286,423,270,391,281,346,296,287,291])
        ])
        func eye(_ near: Bool) -> [VectorShape] {
            let x: Double = profile ? (near ? 368 : 402) : (near ? 271 : 369)
            let y: Double = profile ? 210 : 208
            let w: Double = profile ? (near ? 0.80 : 0.14) : 1
            let h: Double = profile && !near ? 0.3 : 1
            var art = [oval(dark,x,y,19*w,25*h), oval("#6DE0C8",x+w,y+4*h,14*w,18*h)]
            art.append(oval("#123340",x+3*w,y-h,10*w,16*h))
            art.append(oval("#FFFAD9",x+6*w,y-8*h,5*w,6*h))
            art.append(oval("#D8F8D9",x-4*w,y+12*h,3*w,2*h))
            art.append(shape(dark,[x-21*w,y-26*h, x-5*w,y-34*h, x+15*w,y-33*h, x+5*w,y-29*h]))
            art.append(oval("#FCB365",x-4*w,y+30*h,13*w,3*h))
            return art
        }
        part("近眼", 20, eye(true))
        part("远眼", profile ? 13 : 21, eye(false))
        part("口鼻", 22, [
            path(white,[278,274, 293,246, 321,226, 347,245, 361,273, 343,290, 302,290],
                 [348,272, 405,237, 430,216, 450,225, 460,246, 424,270, 374,287]),
            path(dark,[308,277, 317,273, 320,261, 324,274, 340,276, 325,280, 320,277],
                 [407,266, 432,257, 449,243, 438,259, 438,259, 428,264, 419,266],nil,0,0.32),
            path(dark,[302,248, 319,242, 337,248, 320,265],
                 [437,227, 453,220, 471,227, 456,246],nil,0,0.83),
            oval("#62617A",profile ? 451 : 315,profile ? 227 : 248,6,2.5)
        ])
    }
    try project.addRigSet(name: "信使 · 转身", roots: [front.id, side.id])
    try project.bakePerspectiveTurn(fromRoot: front.id, toRoot: side.id, start: 0.25, end: 1.25,
                                   degrees: 76, crossing: 0.60)
    try project.bakePerspectiveTurn(fromRoot: side.id, toRoot: front.id, start: 1.75, end: 2.75,
                                   degrees: -76, crossing: 0.40)
    return project
}
