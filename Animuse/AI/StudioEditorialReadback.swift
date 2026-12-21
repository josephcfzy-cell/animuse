import Foundation

extension StudioEditorial {
    /// Numeric cut data only; source names, scene names, archive bytes and
    /// origin digests are never injected into follow-up model prompts.
    static func hints(_ p:Project) -> [String] {
        var result = [String]()
        if let m = p.filmMaster {
            result.append("film_master fps=\(m.fps) frames=\(m.frames) cuts=\(m.cuts.count) staged=\(m.sources.count) source0=\((try? FilmMaster.sourceFrames(p)) ?? 0)")
            if !m.sources.isEmpty {
                result.append("staged source:frames:audio " + m.sources.prefix(16).enumerated().map {
                    "\($0.offset+1):\($0.element.frames):\($0.element.hasAudio)"
                }.joined(separator:" "))
            }
            for (i,c) in m.cuts.prefix(4).enumerated() {
                if c.pictureTake != nil {
                    result.append("master_picture index=\(i) picture_source=\(c.pictureSource) picture_start=\(c.pictureStart)")
                }
                if c.soundTake != nil {
                    result.append("master_sound_take index=\(i) sound_source=\(c.soundSource) sound_start=\(c.soundStart)")
                }
                result.append("master_cut index=\(i) source=\(c.source) start=\(c.start) count=\(c.count) gain=\(c.gain) lead=\(c.lead) tail=\(c.tail) fade=\(c.fadeIn),\(c.fadeOut)")
            }
        }
        for group in p.rigSetList.prefix(6) {
            let labels = group.rootIDs.compactMap { id -> String? in
                guard let b = p.bone(id), let direction = b.rigFacing else { return nil }
                return StudioDiscovery.label(b.name) + "=" + direction.rawValue
            }
            if !labels.isEmpty { result.append("rig_facing " + StudioDiscovery.label(group.name) + " " + labels.joined(separator:" ")) }
        }
        return result
    }

    static func rigReport(_ p:Project,at time:Double) -> String {
        var lines = ["骨架朝向 · \(time)s · 仅使用已有画稿"]
        let inactive = RigActivation(p,at:time).inactive
        for group in p.rigSetList.prefix(64) {
            let parents = (try? p.rigContainers(of:group.id)) ?? []
            let path = parents.compactMap { p.bone($0).map { StudioDiscovery.label($0.name) } }
            let title = (path + [StudioDiscovery.label(group.name)]).joined(separator:" → ")
            let active = group.activeRoot(at:time)
            let members = group.rootIDs.compactMap { id -> String? in
                guard let b = p.bone(id) else { return nil }
                let selected = active == id ? (inactive.contains(id) ? "（上级未启用）" : "（当前）") : ""
                return StudioDiscovery.label(b.name) + ":" + (b.rigFacing?.title ?? "未标记") + selected
            }
            lines.append(title + " · " + members.joined(separator:"，") + " · 切点 \(group.switches.count)")
        }
        if p.rigSetList.isEmpty { lines.append("先新建骨架组，然后用「指定朝向」绑定各视角的根骨。") }
        if p.rigSetList.count > 64 { lines.append("仅显示前 64 组。") }
        return lines.joined(separator:"\n")
    }

    static func layers(_ p:Project,animated:Bool) -> String {
        let index = animated ? AnimatedLayerIndex(p) : nil
        let allowed = LayerMetadataEdit.localIDs(in:p)
        let planes = p.planeDistances()
        let layers = p.sortedLayers.reversed().filter { index?.listed.contains($0.id) ?? true }
        let header = animated ? "动画层 \(index?.authored.count ?? 0) 个，连同关联层共 \(layers.count) 个" : "图层顺序 \(layers.count) 层，自顶向下（面板层序，不含逐帧遮挡）"
        var lines = [header]
        for l in layers.prefix(96) {
            let label = StudioDiscovery.label(l.name)
            let context = index?.authored.contains(l.id) == false ? " · 上级或引导" : ""
            let eye = l.visible ? "开" : "关"
            let mode = allowed.contains(l.id) ? "" : " · 引用只读"
            var depth = p.camera.multiplane?.enabled == true ? " · \(planes[l.id] ?? MultiplaneCamera.reference)m" : ""
            if let z = l.planeTravel, let a = z.keys.first, let b = z.keys.last {
                let mode = p.camera.multiplane?.enabled == true ? "线性" : "暂停"
                depth = " · 纵深\(mode) \(z.keys.count) 键 · \(a.time)s=\(a.value)m → \(b.time)s=\(b.value)m"
            }
            lines.append("\(label) · order=\(l.order) · 眼睛\(eye)" + context + mode + depth)
        }
        if layers.count > 96 { lines.append("仅显示前 96 条。") }
        return lines.joined(separator:"\n")
    }

    /// This reads the staged EDL only. Actual disk parts are inspected by
    /// the native renderer after the user chooses recovery in the panel.
    static func masterRecovery(_ p:Project) -> (FilmMaster,[Range<Int>])? {
        guard let master = p.filmMaster, (try? master.validate(in:p)) != nil,
              let ranges = try? MasterCutRecovery.ranges(master.cuts.map(\.count),through:master.frames)
        else { return nil }
        return (master,ranges)
    }

    static func masterRecoverySample(_ frame:Int,in master:FilmMaster) -> Int {
        FilmMasterMedia.samples(frame,fps:master.frameClock.numerator,denominator:master.frameClock.denominator)
    }

    /// Only a declared, audible edit. We do not resolve, decode or certify
    /// the dry file. The clock and signed translation equal the real mixer.
    static func masterRecoveryCue(_ p:Project,master:FilmMaster,cutIndex i:Int,start:Int) -> [String:Int]? {
        let cut = master.cuts[i], id = cut.soundSource
        guard cut.gain > 0, id == 0 ? p.audio != nil : master.sources[id-1].hasAudio else { return nil }
        let cue = FilmMasterMedia.Cue(cut,at:start,clock:master.frameClock)
        let first = max(0,cue.begin), until = min(masterRecoverySample(master.frames,in:master),cue.end)
        guard first < until else { return nil }
        return ["cut":i+1,"source":id,"first_sample":first,"until_sample":until,
                "source_first_sample":first+cue.offset]
    }

    static func inspect(_ a:ActionSpec,in p:Project,at time:Double) -> String? {
        switch a.shape {
        case "canvas": return CanvasFormat.summary(p) + "。画布尺寸并非渲染能力或输出认证。"
        case "rig_directions": return rigReport(p,at:time)
        case "animated_layers","layer_order": return layers(p,animated:a.shape == "animated_layers")
        case "master":
            let offset = Int(a.target) ?? 0
            let cuts = p.filmMaster?.cuts ?? []
            if offset >= cuts.count && !a.target.isEmpty { return "没有镜\(offset+1)，当前母时间轴共 \(cuts.count) 镜。" }
            let lines = cuts.enumerated().dropFirst(offset).prefix(24).map {
                "镜\($0.offset+1) 场次「\(StudioDiscovery.label($0.element.scene))」"
            }
            let next = cuts.count > offset+24 ? ["继续查看：检查母时间轴 镜\(offset+25)"] : []
            return ([p.masterSummary(start:offset)] + lines + next).joined(separator:"\n")
        case "master_recovery":
            guard let (master,ranges) = masterRecovery(p) else { return "当前没有有效母片，无法制定恢复计划。没有开始渲染。" }
            let first = ranges.prefix(6).enumerated().map { i,r in "镜\(i+1) 第\(r.lowerBound)–\(r.upperBound-1)帧" }
            let clock = "\(master.frameClock.label) fps · 48 kHz 对应\(masterRecoverySample(master.frames,in:master))样本/声道"
            return "母片可按\(ranges.count)镜检查恢复 · \(master.frames)帧 · " + clock + " · " + first.joined(separator:"；") +
                "。尚未检查本机缓存，也没有开始渲染。打开母时间轴，可启用「保留已验镜头，可恢复导出」。声音在输出前重混。"
        case "master_lift","master_lift_two": return StudioMasterLift.read(a,in:p)
        case "master_insert_span": return StudioMasterInsertSpan.read(a,in:p)
        case "master_relocate": return StudioMasterRelocate.read(a,in:p)
        case "master_overwrite": return StudioMasterOverwrite.read(a,in:p)
        case "master_extract":
            guard let first = Int(exactly:a.from), let last = Int(exactly:a.to), first >= 0,
                  first <= last, last < FrameClock.maxProductionFrames else { return "请核对母片帧段。" }
            return StudioMasterExtract.read(p,range:first..<(last+1))
        case "master_slip":
            guard let n = Int(a.target), (1...FilmMaster.maxCuts).contains(n),
                  let limits = try? p.masterSlipRange(at:n-1), let row = StudioMasterPicture.Row(n,in:p)
            else { return "该镜号不存在或声画源不完整。未修改。" }
            return row.text + "。素材可前移\(-limits.lowerBound)帧、后移\(limits.upperBound)帧；剪辑点不变。"
        case "master_slide":
            return StudioMasterSlide.Window(Int(a.target) ?? 0,in:p)?.text ?? "需要一个前后均有镜头的中间镜号。"
        case "master_roll":
            return StudioMasterRoll.Boundary(Int(a.target) ?? 0,in:p)?.text ?? "此母片镜号后没有相邻镜头，不能滚动。"
        case "master_picture", "master_sound_take":
            return StudioMasterPicture.Row(Int(a.target) ?? 0,in:p)?.text ?? "这个母片镜号不存在。未修改。"
        case "shot_camera":
            return StudioShotFraming.Shot(Int(a.target) ?? 0,in:p)?.report ?? "该镜头缺少独立的相机切点，或受其他通道控制。未修改。"
        case "master_frame":
            guard let f = Int(a.target), let m = p.filmMaster, let which = m.index(at:f) else { return "此帧不在母时间轴范围内。" }
            return "母片第 \(f) 帧 → 镜\(which.cut+1) · 源\(which.source) 第 \(which.frame) 帧。未读取镜头文件。"
        case "moho_overlay":
            if a.target.isEmpty { return MohoPreflight.overlaySummary(p) }
            guard let l = StudioActions.exactLayer(a.target,in:p) else { return "请给出唯一的本机图层名，未读取原件。" }
            return MohoPreflight.overlaySummary(p,layerID:l.id)
        default: return nil
        }
    }
}
