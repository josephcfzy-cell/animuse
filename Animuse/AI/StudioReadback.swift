import Foundation

/// Project-only observations shared by the discovery sheet and the next
/// planning pass. Neither note bodies nor audio labels are included. Never
/// instantiate a service, enumerate a library or serialize imported bytes.
enum StudioReadback {
    static func lane(_ layer: Layer, in p: Project) -> String? {
        guard let l = layer.stageLane else { return nil }
        var line = "lane \(StudioDiscovery.label(layer.name)) · \(l.kind.title) (\(l.kind.rawValue))"
        if let span = StageLanes.range(of:layer,in:p) { line += " [\(span.lowerBound),\(span.upperBound))s" }
        line += StageLanes.isMuted(layer,in:p) ? " muted" : " enabled"
        if let name = p.bone(l.root)?.name { line += " root=" + StudioDiscovery.label(name) }
        if let id = l.clip, let slot = p.audioArrangement?.clips.firstIndex(where:{ $0.id == id }) {
            line += " clip=\(slot+1)"
        }
        if let play = l.playback {
            line += " offset=\(play.offset) rate=\(play.rate) " + (play.loop ? "loop" : "once")
            if let period = layer.stagePeriod { line += " source=\(period)s" }
            if let cut = play.window, let m = layer.mediaSamples {
                line += " samples=\(cut.first)...\(cut.last)/\(m.count) " + (cut.reverse ? "reverse" : "forward")
                line += " origin=\(m.originFrame ?? 0)@\(m.frameClock.label)"
                if let id = cut.sound, let i = p.audioArrangement?.clips.firstIndex(where: { $0.id == id }) {
                    line += " soundClip=\(i+1)"
                    if let n = cut.pitchFrames { line += " pitch=preserve(\(n)@48000)" }
                }
            }
        }
        if let stem = l.playback?.window?.sound ?? l.clip,
           l.playback?.window?.sound != nil || p.layers.contains(where: { $0.stageLane?.playback?.window?.sound == stem }) {
            line += " paired=1; use sequence_layer.sync (移动音画)"
            if p.audioArrangement?.needsRender == true { line += " mix=pending" }
        }
        if let note = l.text { line += " 字数=\(note.count)" }
        return line
    }

    static func binds(_ layer: Layer, in p: Project) -> String? {
        guard layer.hasPoseOffsets, !layer.skinBaseIDs.isEmpty else { return nil }
        let names = layer.skinBaseIDs.compactMap { p.bone($0).map { StudioDiscovery.label($0.name) } }
        let prefix = layer.smoothBindOffsets == nil ? "" : "多骨"
        return "\(prefix)保姿绑定 \(StudioDiscovery.label(layer.name)) → " + names.joined(separator:",")
    }

    static func rig(_ g: RigSet, in p: Project) -> String {
        func name(_ id: UUID) -> String { p.bone(id).map { StudioDiscovery.label($0.name) } ?? "?" }
        let cuts = g.switches.prefix(24).map { cut in "\(cut.time)s→" + name(cut.rootID) }.joined(separator:",")
        let roots = g.rootIDs.prefix(16).map(name).joined(separator:",")
        return "rig_set \(StudioDiscovery.label(g.name)) · 默认 \(name(g.initialRootID)) · 切点 \(g.switches.count) " +
            cuts + (g.switches.count > 24 ? "…" : "") + " · 成员 " + roots
    }

    static func notes(_ p: Project) -> String? {
        let notes = p.markersList.filter { $0.name.hasPrefix(ReviewDraftNote.prefix) }
        guard !notes.isEmpty else { return nil }
        let frames = notes.prefix(48).map { String(Int(exactly:($0.time * p.frameRate).rounded()) ?? -1) }
        return "本机审片标记 \(notes.count) · 帧号 " + frames.joined(separator:",") +
            (notes.count > 48 ? "…" : "") + "。未读取评论正文或服务器状态。"
    }

    static func controls(_ p: Project) -> [String] {
        let hidden = p.bones.filter { $0.tags.contains(RigVisibility.tag) }
        var followers=[String]()
        for b in p.bones.lazy.filter({ $0.fkFollow != nil }).prefix(48) {
            for axis in FKFollowSpec.Axis.allCases {
                guard let f=b.fkFollow?[axis], let driver=p.bone(f.source) else { continue }
                followers.append("fk_follow \(StudioDiscovery.label(b.name)) ← \(StudioDiscovery.label(driver.name)) · \(axis.title) shape=\(axis.rawValue) frames=\(f.frames) mix=\(f.mix)")
            }
        }
        guard !hidden.isEmpty else { return followers }
        let names = hidden.prefix(64).map { StudioDiscovery.label($0.name) }.joined(separator:",")
        return ["编辑器隐藏控制骨 \(hidden.count) · " + names + (hidden.count > 64 ? "…" : "")] + followers
    }

    static func hints(_ p: Project) -> [String] {
        var data = [String]()
        if let state = notes(p) { data.append(state) }
        data += controls(p).prefix(3)
        data += p.rigSetList.prefix(3).map { rig($0,in:p) }
        for layer in p.layers where data.count < 12 {
            if let state = lane(layer,in:p) { data.append(state) }
            else if let bind = binds(layer,in:p) { data.append(bind) }
            else if let source = layer.mediaSamples {
                data.append("lane_video candidate " + StudioDiscovery.label(layer.name) + " samples=\(source.count)")
            }
        }
        return data
    }

    static func batch(_ p: Project) -> String {
        guard p.canvasWidth.isFinite, p.canvasHeight.isFinite,
              (1...100000).contains(p.canvasWidth), (1...100000).contains(p.canvasHeight),
              (1...240).contains(p.fps), p.duration.isFinite, (0...86400).contains(p.duration), p.duration > 0
        else { return "请检查当前工程的画布、时长和帧率。未创建任务。" }
        let w = max(16,Int(p.canvasWidth) & ~1), h = max(16,Int(p.canvasHeight) & ~1)
        let frames = max(1,Int(ceil(p.duration * p.frameRate - 1e-6)))
        var lines = ["当前工程 · \(w)×\(h) · \(p.frameClock.label) fps · \(frames) 帧 · \(p.duration)s"]
        if let arrangement = p.audioArrangement {
            lines.append(arrangement.isPublished(in:p) ? "混音与工程同步。未校验文件。" : "混音未发布或已过期：带声音合片前请重新发布混音。")
        } else { lines.append(p.audio == nil ? "无主音轨。" : "已有音轨，未校验文件。") }
        lines.append("合片要求同尺寸、同帧率，镜头间硬切。请单独发送「打开渲染队列」选择镜头。未读取其他工程，也未入队。")
        return lines.joined(separator:"\n")
    }

    /// A cheap structural check only. Exact dat export/compatibility checks
    /// belong to the exchange sheet, never the model's planner.
    static func switches(_ p: Project) -> String {
        let all = p.layers.filter { $0.kind == .switchLayer }
        let cels = all.filter(CelExposure.isTrack).count
        let media = all.filter { $0.mediaSamples != nil || $0.meshStage != nil }.count
        let keys = all.reduce(0) { $0 + $1.anim.switchIndex.keys.count }
        let names = Dictionary(p.layers.map { ($0.id,$0.name) },uniquingKeysWith:{ x,_ in x })
        var conflicts = 0
        for l in all where l.mediaSamples == nil && l.meshStage == nil {
            let children = l.childIDs.compactMap { names[$0] }
            if children.count != l.childIDs.count || Set(children).count != children.count ||
                children.contains(where: { $0.isEmpty || $0.utf8.count > 512 || $0.count > 128 ||
                    $0.trimmingCharacters(in:.whitespacesAndNewlines) != $0 ||
                    $0.rangeOfCharacter(from:.controlCharacters.union(.newlines)) != nil }) {
                conflicts += 1
            }
        }
        return """
        当前工程 · 切换轨 \(all.count) · 画格轨 \(cels) · 媒体或模型轨 \(media) · 切点 \(keys)
        直接子层重名、缺失或命名不规范的非媒体轨：\(conflicts)。媒体轨不能当作口型表。
        仅结构统计，不代表桌面 Moho 兼容或已导出。请单独发送「打开 Moho 工程交换」手动选择轨道和文件。
        """
    }
}
