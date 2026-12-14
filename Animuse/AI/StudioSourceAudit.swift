import Foundation

/// Audit only the document's local provenance and editing metadata. Do not
/// inspect the device's filesystem or reveal filenames, URLs or fingerprints.
enum StudioSourceAudit {
    /// Only one source per content group is suggested. If registered copies
    /// disagree on names, or a name maps to different content, ask for review.
    /// Never infer a path, propagate a bookmark or overwrite an existing route.
    static func pairs(in p:Project) -> [Int:Set<Int>] {
        let registered = PortableMedia.entries(in:p).filter { $0.stamp != nil }
        let byLeaf = Dictionary(grouping:registered.filter { $0.leaf != nil },by:{ $0.leaf })
        let conflict = Set(byLeaf.compactMap { key,items -> String? in
            Set(items.compactMap(\.stamp)).count > 1 ? key : nil
        })
        var result = [Int:Set<Int>]()
        for items in Dictionary(grouping:registered,by:{ $0.stamp }).values {
            let names = Set(items.compactMap(\.leaf))
            guard names.count == 1, let name = names.first, !conflict.contains(name),
                  let first = items.first(where:{ $0.leaf == name }) else { continue }
            let slots = Set(items.filter { $0.leaf == nil && $0.id.title == first.id.title &&
                $0.samples == first.samples && $0.slot <= 32768 }.map(\.slot))
            if first.slot <= 32768 && !slots.isEmpty { result[first.slot] = slots }
        }
        return result
    }

    static func selectable(_ l:Layer) -> Bool {
        guard let n = l.psdBinding?.sourceIndex, (0..<32768).contains(n) else { return false }
        return (l.kind == .image || l.kind == .group) && !l.tags.contains("psd-matte") &&
            !l.tags.contains("adjustment") && !l.tags.contains("psd-coverage") && l.psdArchive == nil
    }
    static func answer(_ p:Project) -> String {
        let entries = PortableMedia.entries(in:p)
        let stamped = entries.filter { $0.stamp != nil }
        let portable = stamped.filter { $0.leaf != nil }
        let byLeaf = Dictionary(grouping:portable,by:{ $0.leaf })
        let conflicts = byLeaf.values.filter { Set($0.compactMap { $0.stamp }).count > 1 }
        let slots = conflicts.flatMap { $0.map(\.slot) }.sorted()
        var lines = ["来源诊断 · 只读当前工程，未访问外部文件",
                     "媒体 \(entries.count) 项 · 来源登记 \(stamped.count) 项 · 可比对叶名 \(portable.count) 项"]
        if !slots.isEmpty {
            lines.append("同名不同内容的素材编号 " + slots.prefix(64).map(String.init).joined(separator:",") +
                         "。迁移时须核对目录后缀和文件内容。")
        }
        if stamped.count > portable.count {
            lines.append("缺少跨机叶名的素材编号 " + stamped.filter { $0.leaf == nil }.prefix(64).map { String($0.slot) }.joined(separator:","))
        }
        let matches = pairs(in:p)
        for source in matches.keys.sorted().prefix(16) {
            guard let slots = matches[source] else { continue }
            lines.append("同源登记 media \(source) " + slots.sorted().prefix(32).map(String.init).joined(separator:" "))
        }
        let plates = Dictionary(grouping:p.layers.filter(selectable),by:{ $0.psdBinding?.batch })
        let batches = StudioMedia.psdBatches(in:p)
        let layers = Dictionary(grouping:p.layers.compactMap(\.psdBinding),by:{ $0.batch })
        let archived = p.layers.filter { $0.psdArchive != nil }.count
        lines.append("PSD \(batches.count) 批 · 独立归档 \(archived) 层")
        for (idx,id) in batches.prefix(32).enumerated() {
            let group = layers[id] ?? []
            let choices = (plates[id] ?? []).compactMap { $0.psdBinding?.sourceIndex }.sorted()
            if !choices.isEmpty {
                lines.append("第 \(idx+1) 批可选源层号 · " + choices.prefix(64).map { String($0+1) }.joined(separator:","))
            }
            let unique = Set(group.map(\.component)).count == group.count
            let ready = group.filter { $0.registration?.valid == true && $0.sourceIndex != nil && $0.record != nil }.count
            let original = group.filter { $0.original != nil }.count
            lines.append("第 \(idx+1) 批 · \(group.count) 层，结构记录 \(ready) 层，原图指纹 \(original) 层" +
                         (unique && ready == group.count ? "。合并前仍需核对源稿。" : "。记录有缺失或冲突，先复核对应关系。"))
        }
        if batches.count > 32 { lines.append("仅展开前 32 批 PSD。") }
        let findings = MohoPreflight.inspect(p,includeProduction:true).findings
        let missing = findings.filter { $0.level == .omitted }.count
        let approximate = findings.filter { $0.level == .approximation }.count
        let limits = findings.filter { $0.level == .limit }.count
        lines.append("Moho 交换 · 原件指纹" + (p.mohoOrigin == nil ? "缺失" : "已记录") +
                     " · 可能丢失 \(missing) 类，近似 \(approximate) 类，限制 \(limits) 类")
        for item in findings.prefix(12) {
            lines.append("· " + item.scope + " × " + String(item.count))
        }
        if !p.isIntegerFrameRate { lines.append("当前为分数帧率。保留式回写要求与原件帧率一致；支持 23.976、29.97、59.94，重选原件时再核对。") }
        lines.append("可用「检查Moho原件」查看候选通道。桌面互开需在原厂软件中复核。")
        return lines.joined(separator:"\n")
    }
}
