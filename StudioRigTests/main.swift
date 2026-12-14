// Run from the project root with bash:
// bash StudioRigTests/run.sh
import Foundation

// A moving IK wrist plus a Smart Bone driving both an IK joint and an unconstrained
// descendant. Measure the local angle *after* the solver rebuilds world matrices.
var checks = 0
var failures: [String] = []
func check(_ ok: Bool, _ message: String) {
    checks += 1
    if !ok { failures.append(message) }
}

func delta(_ p: Pose, _ bone: Bone) -> Double {
    Angle.difference(p.boneWorldAngle(bone), p.parentWorldAngle(of: bone) + bone.restAngle * Angle.deg2rad) * Angle.rad2deg
}

func testRig() throws {
    var dial = Bone(name: "grip")
    dial.anim.rotation.setKey(time: 0, value: 0, easing: .linear)
    dial.anim.rotation.setKey(time: 1, value: 45)
    let arm = Bone(name: "arm", head: Vec2(120, 80), length: 52, restAngle: 10)
    var handle = Bone(name: "target", head: Vec2(174, 112), isIKTarget: true)
    handle.anim.x.setKey(time: 0, value: 0, easing: .linear)
    handle.anim.x.setKey(time: 1, value: -24)
    let forearm = Bone(name: "forearm", parentID: arm.id, head: Vec2(52, 0), length: 40,
                       restAngle: -7, ikTargetID: handle.id)
    let finger = Bone(name: "finger", parentID: forearm.id, head: Vec2(40, 0), length: 14, restAngle: 12)
    let accent = Layer(name: "glove", kind: .vector, boundBoneIDs: [finger.id], bindingMode: .rigid)
    let open = Layer(name: "open", kind: .vector)
    let closed = Layer(name: "closed", kind: .vector)
    var hand = Layer(name: "hand", kind: .switchLayer, childIDs: [open.id, closed.id])
    hand.anim.switchIndex.setKey(time: 0, value: 0)
    var rig = Project()
    rig.bones = [dial, arm, forearm, finger, handle]
    rig.layers = [accent, hand, open, closed]
    rig.smartBones = [SmartBone(name: "close", boneID: dial.id, targets: [
        .init(kind: .boneRotation, targetID: finger.id, from: 0, to: 32),
        .init(kind: .boneRotation, targetID: forearm.id, from: 0, to: 40),
        .init(kind: .layerX, targetID: accent.id, from: 0, to: 8),
        .init(kind: .layerOpacity, targetID: accent.id, from: 1, to: 0.25),
        .init(kind: .layerSwitch, targetID: hand.id, from: 0, to: 1)
    ])]

    let saved = try ProjectFile.decode(JSONEncoder().encode(rig))
    let fi = rig.boneIndex(finger.id)!
    let ai = rig.boneIndex(forearm.id)!
    var keyed = rig
    keyed.bones[fi].anim.rotation.setKey(time: 0, value: -11)
    keyed.layers[0].anim.x.setKey(time: 0, value: -3)
    keyed.layers[0].anim.opacity.setKey(time: 0, value: 0.7)
    var limited = rig
    limited.bones[fi].constraints = AngleConstraint(minDeg: -10, maxDeg: 16)
    var unlinked = rig
    unlinked.bones[ai].ikTargetID = nil
    var missing = rig
    missing.bones[ai].ikTargetID = UUID()

    for frame in 0...24 {
        let t = Double(frame) / 24
        let p = Pose(project: rig, time: t)
        let restored = Pose(project: saved, time: t)
        let alternate = Pose(project: keyed, time: t)
        let noIK = Pose(project: unlinked, time: t)
        let broken = Pose(project: missing, time: t)
        check(p.boneTail(forearm).distance(to: p.boneHead(handle)) < 1e-7, "IK elbow must still reach the handle at \(frame)")
        check(abs(delta(p, finger) - 32*t) < 1e-7, "lost Smart Bone grip after IK at \(frame)")
        check(abs(delta(noIK, forearm) - 40*t) < 1e-7, "inactive IK joint should accept its Smart Bone at \(frame)")
        check(abs(delta(alternate, finger) + 11) < 1e-7, "explicit finger key must win at \(frame)")
        check(abs(delta(Pose(project: limited, time: t), finger) - min(16, 32*t)) < 1e-7, "finger constraint lost at \(frame)")
        check(broken.boneWorld == noIK.boneWorld, "missing IK handle redirected arm at \(frame)")
        check(restored.boneWorld == p.boneWorld && restored.layerTransform == p.layerTransform, "round trip changed pose at \(frame)")
        check(abs(p.layerTransform[accent.id]!.apply(.zero).x - 8*t) < 1e-7, "layer translation lost at \(frame)")
        check(abs(p.layerOpacity[accent.id]! - (1 - 0.75*t)) < 1e-7, "layer opacity lost at \(frame)")
        check(alternate.layerTransform[accent.id]!.apply(.zero).x == -3 && alternate.layerOpacity[accent.id] == 0.7,
              "explicit layer keys must win at \(frame)")
        check(p.activeChild[hand.id] == noIK.activeChild[hand.id], "IK changed switch selection at \(frame)")
    }
    check(Pose(project: rig, time: 0).activeChild[hand.id] == open.id, "rest switch should stay open")
    check(Pose(project: rig, time: 1).activeChild[hand.id] == closed.id, "driven switch should close")
}

try testRig()
if !failures.isEmpty {
    print("\(failures.count)/\(checks) failed: " + failures.prefix(6).joined(separator: "; "))
    exit(1)
}
print("Studio rig: \(checks) checks passed")
