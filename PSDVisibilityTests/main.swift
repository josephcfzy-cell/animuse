import Foundation

var mouth = Layer(name: "Mouth", kind: .switchLayer)
mouth.anim.switchIndex.setKey(time: 0, value: 0)
mouth.anim.switchIndex.setKey(time: 1, value: 1)
var closed = Layer(name: "Closed group", kind: .group, parentID: mouth.id)
var open = Layer(name: "Open group", kind: .group, parentID: mouth.id)
let seam = Layer(name: "Front closed", kind: .vector, parentID: closed.id)
let oval = Layer(name: "Side open", kind: .vector, parentID: open.id)
closed.childIDs = [seam.id]; open.childIDs = [oval.id]
mouth.childIDs = [closed.id, open.id]
var p = Project(name: "Nested cels")
p.layers = [mouth, closed, open, seam, oval]
var pose = Pose(project: p, time: 0)
precondition(PSDLayerVisibility.isVisible(seam, in: pose))
precondition(!PSDLayerVisibility.isVisible(oval, in: pose))
pose = Pose(project: p, time: 1)
precondition(!PSDLayerVisibility.isVisible(seam, in: pose))
precondition(PSDLayerVisibility.isVisible(oval, in: pose))
mouth.visible = false
p.layers[0] = mouth
pose = Pose(project: p, time: 1)
precondition(!PSDLayerVisibility.isVisible(oval, in: pose))
print("PASS PSD visibility follows nested mouth switch and parent visibility.")
