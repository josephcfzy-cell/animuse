import Foundation

extension StudioChatTests {
    static func audioFixture() throws -> Project {
        var p = Project(name: "念白")
        p.fps = 24
        p.duration = 3
        var group = Layer(name: "口型组", kind: .switchLayer, tags: ["mouth"])
        let slots = ["mouth_closed", "mouth_small", "mouth_open", "mouth_wide", "mouth_smile"]
        let layers = slots.enumerated().map { n, name in
            Layer(name: name, kind: .vector, parentID: group.id, order: n + 1,
                  art: VectorArt(shapes: [VectorShape(fillHex: "#8A293A", commands: [
                    .move(Vec2(50, 50)), .line(Vec2(100, 50)), .line(Vec2(75, 52 + Double(n) * 10)), .close
                  ])]))
        }
        group.childIDs = layers.map(\.id)
        p.layers = [group] + layers
        return p
    }
}
