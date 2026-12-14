import Foundation

/// A reviewed PSD update may *detach* absent source records, never delete
/// local artwork. This type does not read files or start monitoring. The
/// pixel-only path cannot reach it, even when the user enabled monitoring.
struct PSDArchiveLayout {
    enum Issue: LocalizedError {
        case legacy, ambiguous, conflict, nothing, budget
        var errorDescription: String? {
            switch self {
            case .legacy: return "旧批次缺少源记录。请先用「合并 PSD 图层」选择删层前的原版，核对并确认，再归档。"
            case .ambiguous: return "源记录无法可靠区分。请保留可核对的原图层、唯一 ID 或原名；改挂、尺寸或蒙版变化请另行导入。"
            case .conflict: return "本机层级、层序或跨层依赖有冲突，不能安全归档。请另行导入对照。"
            case .nothing: return "源文件没有可归档的移除层。只换图请用「刷新 PSD 图稿」，新增或调序请用「合并 PSD 图层」。"
            case .budget: return "保留本机归档后图层过多，未改动工程。"
            }
        }
    }
    let batch: UUID
    let active: [Layer]
    let all: [Layer]
    let ids: Set<UUID>
    let detached: Set<UUID>
    let position: Int

    /// Every previously approved component must have one unambiguous owner.
    /// A changed rectangle, reparenting, or loss of just a stencil therefore
    /// cannot masquerade as a deletion followed by insertion of unrelated art.
    static func removalIDs(old:[Layer], incoming:[Layer]) throws -> Set<UUID> {
        func records(_ layers:[Layer]) throws -> Set<MediaIdentity> {
            var result = Set<MediaIdentity>(), sources = Set<MediaIdentity>()
            for l in layers {
                guard let record = l.psdBinding?.record else { throw Issue.legacy }
                if record.primary && !result.insert(record.source).inserted { throw Issue.ambiguous }
                sources.insert(record.source)
            }
            guard sources == result else { throw Issue.ambiguous }
            return result
        }
        let oldRecords = try records(old), newRecords = try records(incoming)
        let incomingKeys = Set(incoming.compactMap { $0.psdBinding?.component })
        var removed = Set<UUID>(), retainedArtwork = false, nameOnly = false
        for l in old {
            // A partially migrated document must not use missing retained
            // ranks to bypass checks for detached records or their labels.
            guard let stamp = l.psdBinding, let record = stamp.record,
                  stamp.registration?.valid == true, let rank = stamp.sourceIndex,
                  old.indices.contains(rank) else { throw Issue.legacy }
            if incomingKeys.contains(stamp.component) {
                if l.kind == .image && !l.tags.contains("psd-matte") { retainedArtwork = true }
                continue
            }
            guard !newRecords.contains(record.source) else { throw Issue.ambiguous }
            if record.named { nameOnly = true }
            removed.insert(l.id)
        }
        guard !removed.isEmpty else { throw Issue.nothing }
        // A rename of an ID-less source is indistinguishable from a removal
        // plus an addition. Never infer that combination from names alone.
        guard retainedArtwork,
              !nameOnly || newRecords.isSubset(of:oldRecords),
              !incoming.contains(where:{ l in
                  guard let r = l.psdBinding?.record else { return true }
                  return r.named && !oldRecords.contains(r.source)
              }) else { throw Issue.ambiguous }
        return removed
    }

    init(in p:Project,batch:UUID,selected:[Int],detached:Set<UUID>) throws {
        self.batch = batch
        self.detached = detached
        let active = selected.map { p.layers[$0] }.sorted { $0.order < $1.order }
        let archived = p.layers.filter { $0.psdArchive?.batch == batch }
        let all = (active + archived).sorted { $0.order < $1.order }
        let ids = Set(all.map(\.id))
        guard let first = all.first, let last = all.last, ids.count == all.count,
              Set(all.map(\.order)).count == all.count, Set(p.layers.map(\.id)).count == p.layers.count,
              let position = p.layers.firstIndex(where:{ ids.contains($0.id) }) else { throw Issue.conflict }
        self.active = active; self.all = all; self.ids = ids; self.position = position
        let byID = Dictionary(uniqueKeysWithValues:all.map { ($0.id,$0) })
        let siblings = Dictionary(grouping:all,by:\.parentID)
        let linked = Set(p.linkedSceneList.flatMap { Array($0.layers.values) + [$0.groupID] })
        guard ids.isDisjoint(with:linked) else { throw Issue.conflict }
        for l in p.layers {
            try Task.checkCancellation()
            // A mask source is sampled even when its eye is closed. Refuse to
            // leave any such dependency crossing the new archive boundary.
            if !detached.isEmpty {
                guard !l.maskStencils.contains(where:{ detached.contains($0.source) != detached.contains(l.id) }),
                      !l.memberMaskRulesTouch(detached) else { throw Issue.conflict }
            }
            if !ids.contains(l.id) {
                guard !(first.order...last.order).contains(l.order), !ids.contains(l.parentID ?? l.id),
                      ids.isDisjoint(with:l.childIDs) else { throw Issue.conflict }
                continue
            }
            let parent = l.parentID.flatMap { byID[$0] }
            guard l.parentID == nil || (parent != nil && (parent?.order ?? l.order) < l.order),
                  l.childIDs == (siblings[l.id] ?? []).map(\.id),
                  l.memberMask == nil else { throw Issue.conflict }
            if let local = l.psdArchive {
                guard l.psdBinding == nil,
                      local.folder == l.id ? l.kind == .group : parent?.psdArchive?.folder == local.folder
                else { throw Issue.conflict }
            } else {
                guard let stamp = l.psdBinding, parent?.psdArchive == nil,
                      stamp.record == nil || stamp.record?.parent == parent?.psdBinding?.component,
                      detached.contains(l.id) || !detached.contains(l.parentID ?? l.id)
                else { throw Issue.conflict }
            }
        }
    }

    /// Keep each contiguous run of absent siblings under one invisible,
    /// non-isolating, identity-transform folder in the original parent.
    /// Children retain their own visibility, offsets, artwork, rig and keys.
    /// Future structural updates reinsert those branches beside the previous
    /// surviving sibling, never rebind them if a source ID is reused.
    func install(_ ordered:[Layer],in p:inout Project,archiveRows:inout [String]) throws {
        guard let tail = all.last else { throw Issue.conflict }
        var records = [UUID:Layer](), leading = [UUID?:[UUID]](), after = [UUID:[UUID]]()
        var previous = [UUID?:UUID](), runs = [UUID?:UUID]()
        var names = Set((p.layers+ordered).map { $0.name.lowercased().filter { !$0.isWhitespace } })
        var serial = 1
        func anchor(_ id:UUID, to parent:UUID?) {
            if let sibling = previous[parent] { after[sibling,default:[]].append(id) }
            else { leading[parent,default:[]].append(id) }
        }
        func nextName() -> String {
            while !names.insert("归档画稿\(serial)").inserted { serial += 1 }
            return "归档画稿\(serial)"
        }
        for var l in all {
            try Task.checkCancellation()
            let parent = l.parentID
            let nested = parent.flatMap { records[$0]?.psdArchive }
            if l.psdArchive != nil {
                if nested == nil { anchor(l.id,to:parent); runs[parent] = nil }
            } else if detached.contains(l.id) {
                let folder:UUID
                if let nested { folder = nested.folder }
                else {
                    if let existing = runs[parent] { folder = existing }
                    else {
                        var root = Layer(name:nextName(),kind:.group,parentID:parent,visible:false,
                                         pivot:l.pivot,bounds:l.bounds,tags:["psd-archive"])
                        root.psdArchive = .init(batch:batch,folder:root.id)
                        folder = root.id
                        records[folder] = root; runs[parent] = folder; anchor(folder,to:parent)
                    }
                    guard let bounds = records[folder]?.bounds else { throw Issue.conflict }
                    let extent = bounds.isEmpty ? l.bounds : (l.bounds.isEmpty ? bounds : bounds.union(l.bounds))
                    records[folder]?.childIDs.append(l.id)
                    records[folder]?.bounds = extent
                    if !extent.isEmpty { records[folder]?.pivot = extent.center }
                    l.parentID = folder
                }
                guard let label = records[folder]?.name else { throw Issue.conflict }
                let name = String(l.name.prefix(96)).components(separatedBy:.controlCharacters).joined()
                archiveRows.append("\(label) · 原第 \((l.psdBinding?.sourceIndex ?? 0)+1) 项 · \(name)")
                l.psdBinding = nil
                l.psdArchive = .init(batch:batch,folder:folder)
            } else {
                previous[parent] = l.id; runs[parent] = nil
                continue
            }
            guard records.updateValue(l,forKey:l.id) == nil else { throw Issue.conflict }
        }
        func combined(_ list:[UUID],parent:UUID?) -> [UUID] {
            var result = leading[parent] ?? []
            for id in list {
                result.append(id)
                if let archives = after[id] { result += archives }
            }
            return result
        }
        for var l in ordered {
            l.childIDs = combined(l.childIDs,parent:l.id)
            guard records.updateValue(l,forKey:l.id) == nil else { throw Issue.conflict }
        }
        let extras = records.count - all.count
        guard extras >= 0, p.layers.count + extras <= 32768, tail.order < Int.max - 65536,
              p.maxOrder < Int.max - 65536 else { throw Issue.budget }
        let roots = ordered.filter { $0.parentID == nil }.map(\.id)
        var stack = Array(combined(roots,parent:nil).reversed()), rebuilt = [Layer](), rank = 0
        while let id = stack.popLast() {
            guard var l = records.removeValue(forKey:id) else { throw Issue.conflict }
            if l.psdBinding != nil {
                guard rank < ordered.count, ordered[rank].id == id else { throw Issue.conflict }
                rank += 1
            }
            let i = rebuilt.count
            l.order = i < all.count ? all[i].order : tail.order + 1 + i - all.count
            stack.append(contentsOf:l.childIDs.reversed())
            rebuilt.append(l)
        }
        guard records.isEmpty, rank == ordered.count else { throw Issue.conflict }
        var others = p.layers.filter { !ids.contains($0.id) }
        for i in others.indices where others[i].order > tail.order { others[i].order += extras }
        others.insert(contentsOf:rebuilt,at:position)
        p.layers = others
    }
}

private extension Layer {
    func memberMaskRulesTouch(_ ids:Set<UUID>) -> Bool {
        memberMask?.rules.contains(where:{ ids.contains($0.child) }) == true
    }
}
