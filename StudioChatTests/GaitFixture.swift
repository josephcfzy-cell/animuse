import Foundation

extension StudioChatTests {
    /// No factory character, pose aliases or preauthored walk. The two soles
    /// are distinct rigid layers, so the same fixture can also be rasterized.
    static func gaitFixture() throws -> Project {
        var p = Project(name: "Independent walker")
        p.duration = 2; p.fps = 24; p.canvasWidth = 360; p.canvasHeight = 220
        p.transparentBackground = true
        let root = Bone(name: "Walker", head: Vec2(100, 100), length: 24)
        p.bones.append(root)
        for prefix in ["Far", "Near"] {
            let thigh = Bone(name: prefix + "Thigh", parentID: root.id, length: 40, restAngle: 90)
            let shin = Bone(name: prefix + "Shin", parentID: thigh.id, head: Vec2(40, 0), length: 37)
            let foot = Bone(name: prefix + "Foot", parentID: shin.id, head: Vec2(37, 0), length: 20, restAngle: -90)
            let arm = Bone(name: prefix + "Arm", parentID: root.id, head: Vec2(0, -38), length: 41, restAngle: 90)
            p.bones += [arm, shin, thigh, foot]
            let path = Shapes.polygon([Vec2(95, 176), Vec2(115, 176), Vec2(115, 183), Vec2(95, 183)])
            let art = VectorArt(shapes: [.init(fillHex: prefix == "Near" ? "#EE6644" : "#3399FF", commands: path)])
            p.layers.append(Layer(name: prefix + "Sole", kind: .vector, order: p.layers.count, art: art,
                                  bounds: art.bounds, boundBoneIDs: [foot.id], bindingMode: .rigid))
        }
        try ProjectFile.validate(p)
        return p
    }
}
