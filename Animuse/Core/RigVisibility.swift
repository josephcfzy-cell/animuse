import Foundation

/// Editor-only visibility. Hidden controls still drive their child bones,
/// deformation, projection and render geometry; this isn't a rig switch.
enum RigVisibility {
    static let tag = "rig:editor-hidden"

    struct InvalidSelection: LocalizedError {
        var errorDescription: String? { "请选择 1–64 根非引用、非内部的本机控制骨。" }
    }

    private static func selected(_ bones:[UUID], in p:Project) throws -> [Int] {
        let ids = Set(bones)
        guard (1...64).contains(ids.count), ids.count == bones.count,
              !p.linkedSceneList.contains(where: { !$0.bones.values.allSatisfy({ !ids.contains($0) }) })
        else { throw InvalidSelection() }
        let indices = p.bones.indices.filter { ids.contains(p.bones[$0].id) }
        guard indices.count == ids.count, indices.allSatisfy({ !p.bones[$0].tags.contains("local-rig:anchor") })
        else { throw InvalidSelection() }
        return indices
    }

    struct InvalidLabel: LocalizedError {
        var errorDescription: String? { "请填写 1–40 字的单行标牌（留空可移除）和 #RRGGBB 骨色。" }
    }

    static func validColor(_ value:String) -> Bool {
        value.hasPrefix("#") && value.utf8.count == 7 && value.utf8.dropFirst().allSatisfy {
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }
    }

    @discardableResult static func annotate(bones:[UUID], label:String?, color:String, in p:inout Project) throws -> Int {
        guard label.map(Bone.validControlLabel) != false, validColor(color) else { throw InvalidLabel() }
        let indices = try selected(bones,in:p), canonical = color.uppercased()
        var changed = 0
        for i in indices where p.bones[i].controlLabel != label || p.bones[i].colorHex != canonical {
            p.bones[i].controlLabel = label
            p.bones[i].colorHex = canonical
            changed += 1
        }
        return changed
    }

    @discardableResult static func apply(bones:[UUID], hidden:Bool, in p:inout Project) throws -> Int {
        let indices = try selected(bones,in:p)
        var changed = 0
        for i in indices where p.bones[i].tags.contains(tag) != hidden {
            if hidden { p.bones[i].tags.append(tag) }
            else { p.bones[i].tags.removeAll { $0 == tag } }
            changed += 1
        }
        return changed
    }

    /// Descendant order is stable. A disconnected or oversized authored
    /// selection must be explicit instead of partially hiding it.
    static func branch(_ root:UUID, in p:Project) throws -> [UUID] {
        guard p.bone(root) != nil else { throw InvalidSelection() }
        let ids = Set([root]+p.descendants(ofBone:root))
        let list = p.orderedBones.filter { ids.contains($0.id) && !$0.tags.contains("local-rig:anchor") }
        guard (1...64).contains(list.count) else { throw InvalidSelection() }
        return list.map(\.id)
    }
}
