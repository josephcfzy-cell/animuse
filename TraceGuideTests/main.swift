import Foundation

var count = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String = "") {
    count += 1
    precondition(condition(), message)
}

var project = Project(name: "Trace test")
project.duration = 4
project.fps = 24
var bone = Bone(name: "Actor", head: Vec2(200, 400), length: 30)
bone.anim.rotation.keys = [0.2, 0.875, 1, 1.1, 3.24].map { Keyframe(time: $0, value: 8) }
bone.anim.x.keys = [0.875, 1.75].map { Keyframe(time: $0, value: 10) }
project.bones.append(bone)
var other = Bone(name: "Cloth", head: Vec2(200, 400), length: 20)
other.anim.y.keys = [0.98, 1.001].map { Keyframe(time: $0, value: 4) }
project.bones.append(other)
project.camera.x.keys = [0.95, 1.02].map { Keyframe(time: $0, value: 900) }

var settings = TraceSettings()
let frame = 1.0 / Double(project.fps)
let before = try JSONEncoder().encode(project)
check(settings.samples(in: project, at: 1, count: 2).map(\.time) == [1-frame, 1+frame, 1-2*frame, 1+2*frame], "legacy interleaving")
check(settings.samples(in: project, at: 0, count: 2).map(\.past) == [false, false])
check(settings.samples(in: project, at: 4, count: 2).map(\.past) == [true, true])
check(settings.samples(in: project, at: .nan, count: 2).isEmpty)
check(settings.samples(in: project, at: 1, count: 99).count == 12)

settings.mode = .selectedKeys
check(settings.samples(in: project, at: 1, count: 2, boneID: bone.id).map(\.time) == [0.875, 1.1, 0.2, 1.75],
      "actual authored times; shared tracks deduplicate; do not include current frame")
check(settings.samples(in: project, at: 1, count: 2).isEmpty, "selecting no object does not silently select a whole scene")
settings.mode = .sceneKeys
check(settings.samples(in: project, at: 1, count: 2).map(\.time) == [0.98, 1.001, 0.95, 1.02])
settings.futureVisible = false
check(settings.samples(in: project, at: 1, count: 2).map(\.time) == [0.98, 0.95])

settings.past = TracePlacement(x: -80, y: 40, degrees: 45, zoom: 1.65)
settings.future = TracePlacement(x: 15, y: -30, degrees: -14, zoom: 0.8)
for placement in [settings.past, settings.future, TracePlacement()] {
    for rotation in [-3.0, 0.0, 0.8] {
        for scale in [0.15, 1, 2] {
            let center = Vec2(640, 380)
            let projected = placement.applied(center: center, scale: scale, rotation: rotation)
            for point in [center, Vec2(630, 520), Vec2(0, 800), Vec2(1034, 333)] {
                let angle = placement.degrees * Angle.deg2rad
                let expected = ((point - center).rotated(by: angle) * placement.zoom
                                + Vec2(placement.x, placement.y)).rotated(by: rotation) * scale
                let actual = (point - projected.center).rotated(by: projected.rotation) * projected.scale
                check(actual.distance(to: expected) < 0.000_000_01)
            }
        }
    }
}
let after = try JSONEncoder().encode(project)
check(try! JSONDecoder().decode(Project.self, from: before) == JSONDecoder().decode(Project.self, from: after),
      "trace controls never alter project state")
print("PASS Trace Guides: \(count) checks across real channel key times, bounds, and independent ghost transforms")

var graph = Project(name: "Editor list")
var rig = Bone(name: "Rig", head: Vec2(0, 0), length: 12)
rig.anim.x.keys = [Keyframe(time: 0, value: 3)]
let branch = Bone(name: "Rig child", parentID: rig.id, head: Vec2(0, 8), length: 16)
graph.bones = [rig, branch]
let group = Layer(name: "Parent", kind: .group)
var vector = Layer(name: "Follows rig", kind: .vector)
vector.parentID = group.id
vector.boundBoneIDs = [branch.id]
let staticLayer = Layer(name: "Stationary", kind: .vector)
graph.layers = [staticLayer, group, vector]
let filtered = AnimatedLayerIndex(graph)
check(filtered.authored == [vector.id] && filtered.listed == [group.id, vector.id], "only animated dependency plus ancestors")
print("PASS layer filtering: retains hierarchy and recognizes children of animated skeletons")


var authored = Project(name: "Angle and focus keys")
authored.bones = [rig, Bone(name: "Different view", head: Vec2(20, 0), length: 16)]
let set = try authored.addRigSet(name: "Angle grouping", roots: authored.bones.map(\.id))
try authored.switchRig(id: set, rootID: authored.bones[1].id, at: 2)
var lens = MultiplaneCamera()
lens.focus.setKey(time: 1.66, value: 13)
authored.camera.multiplane = lens
let scene = TraceSettings(mode: .sceneKeys)
let focused = TraceSettings(mode: .selectedKeys)
check(scene.samples(in: authored, at: 1.5, count: 2).map(\.time) == [0, 1.66, 2],
      "magnetic guides include focus tracks and rig cut keys")
check(focused.samples(in: authored, at: 1.5, count: 2, boneID: authored.bones[1].id).map(\.time) == [2],
      "magnetic selection includes its own assembled rig's cut")
print("PASS magnetic guides include angle and focus keys")
