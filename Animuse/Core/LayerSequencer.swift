import Foundation

/// Timeline blocks are an alternate *editor* for the same timed artwork. A
/// move translates the original key times, never resamples values or drops IDs.
/// Setup, display gates and source clocks have separate semantics.
enum LayerSequencer {
    enum Command:String, CaseIterable {
        case layer, tree, sync, linked, hide, show, remove
        var title:String {
            switch self {
            case .layer: return "移动单层"
            case .tree: return "移动整组"
            case .sync: return "移动音画"
            case .linked: return "移动联动组"
            case .hide: return "隐藏"
            case .show: return "显示"
            case .remove: return "删除显隐键"
            }
        }
    }
    enum Problem:LocalizedError {
        case target, range, missing, compound, unsupported, stale, pairing, expanded
        var errorDescription:String? {
            switch self {
            case .target: return "请指定唯一的本地图层，不能修改只读引用或内部采样图。"
            case .range: return "入点、显隐键或移动后的动画超出范围，未裁掉原数据。"
            case .missing: return "当前帧没有对应的显隐键，或操作没有产生变化。"
            case .compound: return "引用动作跨组或视频有原声。单片请用“移动音画”；跨图层请用“移动联动组”。"
            case .expanded: return "无法安全联动：动作还驱动骨骼、依赖不完整，或额外关联图层超过 16 个。请先拆分引用。"
            case .pairing: return "请选取已配对的电影轨或原声轨。源身份、裁切或同步位置已变化时不能一起移动。"
            case .unsupported: return "请先将视频或模型转为专用轨；骨骼代理、程序粒子与实时随机笔触不能直接平移。"
            case .stale: return "工程已经改变，请重新打开时间序列器。"
            }
        }
    }
    static func span(_ layer:Layer,in p:Project) -> Range<Double> {
        if let id = layer.stageLane?.clip, let clip = p.audioArrangement?.clips.first(where:{ $0.id == id }) {
            return clip.start..<clip.playbackEnd
        }
        if let span = layer.stageLane?.span, span.valid { return span.start..<span.end }
        let t = layer.timelineBlock?.start ?? 0
        return t..<max(p.duration,t)
    }
    static func spans(_ layer:Layer,in p:Project) -> [Range<Double>] {
        let area = span(layer,in:p)
        guard !area.isEmpty else { return [] }
        if let id = layer.stageLane?.clip {
            return p.audioArrangement?.clips.first(where:{ $0.id == id })?.muted == true ? [] : [area]
        }
        guard layer.visible else { return [] }
        var shown = true, a = area.lowerBound, output = [Range<Double>]()
        for gate in layer.timelineBlock?.gates ?? [] {
            if gate.time >= area.upperBound { break }
            if shown && a < gate.time { output.append(a..<gate.time) }
            a = max(a,gate.time)
            shown = gate.shown
        }
        if shown && a < area.upperBound { output.append(a..<area.upperBound) }
        return output
    }
    static func summary(_ layer:Layer,in p:Project) -> String {
        let area = span(layer,in:p)
        let start = Int(exactly:(area.lowerBound*p.frameRate).rounded()) ?? 0
        let cuts = (layer.timelineBlock?.gates ?? []).prefix(24).map { gate in
            String(Int(exactly:(gate.time*p.frameRate).rounded()) ?? 0) + (gate.shown ? "显" : "隐")
        }
        let stem = layer.stageLane?.playback?.window?.sound ?? layer.stageLane?.clip
        var relationship = ""
        if let stem, layer.stageLane?.playback?.window?.sound != nil ||
                      p.layers.contains(where: { $0.stageLane?.playback?.window?.sound == stem }) {
            let pending = p.audioArrangement?.needsRender == true ? " · 待应用混音" : ""
            relationship = " · 音画关联" + pending
        }
        return "时间块 · 起帧 \(start)" + (cuts.isEmpty ? "" : " · "+cuts.joined(separator:"、")) + relationship
    }

    @discardableResult
    static func apply(_ command:Command,layer id:UUID,frame:Int,in project:inout Project) throws -> String {
        guard let count = project.frameClock.count(seconds:project.duration), (0..<count).contains(frame),
              let index = project.layerIndex(id) else { throw Problem.range }
        let picked = project.layers[index], clock = project.frameClock
        let at = clock.seconds(frame)
        let permitsPair = command == .sync || command == .linked
        let changingTime = command == .tree || command == .layer || permitsPair
        var positions = [UUID:Int](), children = [UUID:[UUID]]()
        for (i,layer) in project.layers.enumerated() {
            guard positions.updateValue(i,forKey:layer.id) == nil else { throw Problem.target }
            if let parent = layer.parentID { children[parent,default:[]].append(layer.id) }
        }
        var ids:Set<UUID> = [id]
        if command == .sync {
            let pair = try pairedLayers(for:picked,in:project)
            ids.insert(pair.video)
            ids.insert(pair.proxy)
        }
        if command == .tree || command == .linked {
            var todo = [id]
            while let here = todo.popLast() {
                for next in children[here] ?? [] {
                    guard ids.insert(next).inserted else { throw Problem.target }
                    todo.append(next)
                }
            }
        }
        let explicit = ids
        if command == .linked {
            // A separate, opt-in command: expand transitively across *live*
            // shared action targets, curves and complete picture/stem pairs. No split,
            // duplicate, bake or cross-rig edits, and no implicit dependencies
            // when moving single layers or ordinary groups.
            ids = try connected(ids, children:children, positions:positions, in:project)
        }
        if let parent = project.layer(picked.parentID), parent.meshStage != nil || parent.mediaSamples != nil {
            throw Problem.target
        }
        var locked = Set<UUID>()
        for link in project.linkedSceneList {
            locked.insert(link.groupID); locked.formUnion(link.layers.values)
        }
        guard locked.isDisjoint(with:ids), !project.layers.contains(where:{
            ids.contains($0.id) && $0.tags.contains(where:{ $0.hasPrefix("animuse:linked:") })
        }) else { throw Problem.target }
        var p = project
        var summary = "\(picked.name) · \(command.title) · 第 \(frame) 帧"
        if !changingTime {
            guard picked.stageLane?.clip == nil, picked.stageLane?.root == nil else { throw Problem.unsupported }
            var block = picked.timelineBlock ?? TimelineBlock()
            if let slot = block.gates.firstIndex(where:{ abs($0.time-at) < 1e-9 }) {
                if command == .remove { block.gates.remove(at:slot) }
                else { block.gates[slot].shown = command == .show }
            } else {
                guard command != .remove else { throw Problem.missing }
                let i = block.gates.firstIndex(where:{ $0.time > at }) ?? block.gates.count
                block.gates.insert(.init(time:at,shown:command == .show),at:i)
            }
            guard block.valid else { throw Problem.range }
            p.layers[index].timelineBlock = block.optional
        } else {
            let origin = span(picked,in:p).lowerBound
            let delta = at-origin
            guard abs(delta) > 1e-9 else { throw Problem.missing }
            let shift = Shift(clock:clock,delta:delta,end:project.duration)
            var audio = false
            for i in project.layers.indices where ids.contains(project.layers[i].id) {
                var layer = project.layers[i]
                if let parent = project.layer(layer.parentID), parent.meshStage != nil || parent.mediaSamples != nil {
                    // Child images are source samples, not separate timeline exposures.
                    guard command != .sync, layer.anim.isEmpty && layer.timelineBlock == nil else { throw Problem.unsupported }
                    continue
                }
                if let clip = layer.stageLane?.clip {
                    guard permitsPair || !project.layers.contains(where:{ $0.stageLane?.playback?.window?.sound == clip }),
                          let n = project.audioArrangement?.clips.firstIndex(where:{ $0.id == clip }),
                          let source = project.audioArrangement?.clips[n] else { throw Problem.compound }
                    let time = try shift.time(source.start)
                    var moved = source; moved.start = time
                    guard moved.playbackEnd <= project.duration+1e-9 else { throw Problem.range }
                    try AudioArrangement.edit(&p,clipIndex:n,start:time)
                    audio = true
                } else {
                    try shift.move(&layer,paired:permitsPair && layer.stageLane?.playback?.window?.sound != nil)
                    p.layers[i] = layer
                }
            }
            // A placement is one object. Never silently split it or move the
            // same action on an unrelated actor to accommodate a layer edit.
            let live = Set(project.actionInstanceList.map(\.clipID))
            var affected = Set<UUID>()
            for clip in project.actionList where live.contains(clip.id) {
                let targets = Set(clip.layers.filter { !$0.value.isEmpty }.map(\.key))
                if targets.isDisjoint(with:ids) { continue }
                guard targets.isSubset(of:ids), clip.bones.values.allSatisfy(\.isEmpty) else { throw Problem.compound }
                affected.insert(clip.id)
            }
            if var items = p.actionInstances {
                for i in items.indices where affected.contains(items[i].clipID) {
                    items[i].start = try shift.time(items[i].start)
                    guard items[i].start < p.duration else { throw Problem.range }
                }
                p.actionInstances = items
            }
            let moved = project.layers.filter { ids.contains($0.id) && $0.sourceSample == nil }
            summary += " · 共 \(moved.count) 层"
            if command == .linked || command == .sync {
                let added = moved.filter { command == .sync ? $0.id != id : !explicit.contains($0.id) }
                if !added.isEmpty { summary += " · 同移：" + added.map { String($0.name.prefix(80)) }.joined(separator:"、") }
                if !affected.isEmpty { summary += " · 联动 \(affected.count) 个动作源的引用" }
            }
            if audio { summary += " · 保留时长，需重新应用混音" }
        }
        guard p != project else { throw Problem.missing }
        try ProjectFile.validate(p)
        project = p
        return summary
    }

    /// Traverse a bounded closure before mutating anything. Each action
    /// edge / pair is visited once even when placements form a cycle. Media
    /// sample children retain their own source clock and are never retimed.
    private static func connected(_ initial:Set<UUID>, children:[UUID:[UUID]], positions:[UUID:Int],
                                  in p:Project) throws -> Set<UUID> {
        let live = Set(p.actionInstanceList.map(\.clipID))
        var owners = [UUID:[Int]]()
        let clips = p.actionList
        for (i,clip) in clips.enumerated() where live.contains(clip.id) {
            for (id,track) in clip.layers where !track.isEmpty { owners[id,default:[]].append(i) }
        }
        let sounds = Set(p.layers.compactMap { $0.stageLane?.playback?.window?.sound })
        var curves = [UUID:[UUID]](), visitedCurves = Set<UUID>()
        for layer in p.layers {
            for group in (layer.curvers ?? []).compactMap(\.sharedID) { curves[group,default:[]].append(layer.id) }
        }
        var ids = initial, pending = Array(initial), seen = Set<Int>(), attached = Set<UUID>()
        var extra = 0
        func include(_ id:UUID) throws {
            guard let slot = positions[id] else { throw Problem.expanded }
            guard ids.insert(id).inserted else { return }
            if p.layers[slot].sourceSample == nil {
                extra += 1
                guard extra <= 16 else { throw Problem.expanded }
            }
            pending.append(id)
        }
        while let id = pending.popLast() {
            guard let slot = positions[id] else { throw Problem.expanded }
            let l = p.layers[slot]
            for child in children[id] ?? [] { try include(child) }
            for group in (l.curvers ?? []).compactMap(\.sharedID) where visitedCurves.insert(group).inserted {
                for peer in curves[group] ?? [] { try include(peer) }
            }
            for i in owners[id] ?? [] where seen.insert(i).inserted {
                let clip = clips[i]
                guard clip.bones.values.allSatisfy(\.isEmpty) else { throw Problem.expanded }
                for (target,track) in clip.layers where !track.isEmpty { try include(target) }
            }
            if let stem = l.stageLane?.clip ?? l.stageLane?.playback?.window?.sound,
               sounds.contains(stem), attached.insert(stem).inserted {
                let pair = try pairedLayers(for:l,in:p)
                try include(pair.video)
                try include(pair.proxy)
            }
        }
        return ids
    }

    /// Only move an intact video/stem pair on an explicit synchronous edit.
    /// No decoder, new media file, new sample rate, or master publication.
    /// Gain, pan, source-anchored automation, fades and mutes remain unchanged.
    private static func pairedLayers(for picked:Layer,in p:Project) throws -> (video:UUID,proxy:UUID) {
        guard let stem = picked.stageLane?.clip ?? picked.stageLane?.playback?.window?.sound
        else { throw Problem.pairing }
        let owners = p.layers.filter { $0.stageLane?.playback?.window?.sound == stem }
        let proxies = p.layers.filter { $0.stageLane?.clip == stem }
        let matching = p.audioArrangement?.clips.filter { $0.id == stem } ?? []
        guard owners.count == 1, let video = owners.first,
              proxies.count == 1, let proxy = proxies.first,
              matching.count == 1, let clip = matching.first,
              case .video(let span,let playback) = video.stageLane,
              let movie = video.mediaSamples, video.externalMedia != nil, let cut = playback.window,
              cut.valid(movie), playback.offset == 0, !playback.loop, playback.clock?.steps.isEmpty != false,
              let signature = cut.soundStamp, clip.source.externalMedia == signature,
              cut.matchesPitch(clip,media:movie,rate:playback.rate),
              clip.score == nil, clip.trimIn == 0, clip.length == clip.source.duration,
              clip.start == span.start, clip.envelope == nil,
              clip.playbackLength <= span.end-span.start+2.0/48_000+1e-9
        else { throw Problem.pairing }
        try movie.validate()
        // A stale window with a valid stem UUID is not sufficient. The
        // mapped frame keys must still address each original sample once.
        let track = video.anim.switchIndex
        guard track.isDiscrete, !track.isMuted, track.modifier == nil, track.keys.count == movie.count,
              video.childIDs.count == movie.count, Set(video.childIDs).count == movie.count,
              !p.smartBoneList.contains(where: { $0.enabled && $0.targets.contains { $0.targetID == video.id } }),
              !p.actionList.contains(where: { $0.layers[video.id]?.switchIndex.keys.isEmpty == false })
        else { throw Problem.pairing }
        let assets = Set(p.assets.map(\.id))
        for (i,key) in track.keys.enumerated() {
            guard key.time == movie.frameClock.seconds(i*movie.hold), let index = Int(exactly:key.value),
                  video.childIDs.indices.contains(index), let child = p.layer(video.childIDs[index]),
                  child.kind == .image, child.parentID == video.id, child.sourceSample == i,
                  let asset = child.assetID, assets.contains(asset) else { throw Problem.pairing }
        }
        let natural = movie.frameClock.seconds((cut.last-cut.first+1)*movie.hold)/playback.rate
        let tolerance = (cut.pitchFrames == nil ? 1.0 : 2.0)/48_000+1e-9
        guard abs(clip.playbackLength-natural) <= tolerance,
              span.end-span.start-natural < 1.0/p.frameRate+1e-9 else { throw Problem.pairing }
        return (video.id,proxy.id)
    }

    private struct Shift {
        let clock:FrameClock
        let delta:Double
        let end:Double
        func time(_ old:Double) throws -> Double {
            let value = old+delta
            guard value >= -1e-10 && value < 1_000_000 else { throw Problem.range }
            let nearest = clock.seconds(Int((value*clock.rate).rounded()))
            return abs(value-nearest) <= max(8*value.ulp,1e-12) ? max(0,nearest) : max(0,value)
        }
        func track(_ track:inout Track,anchor:Bool=false) throws {
            if case .noise = track.modifier {
                let offset = (track.noiseClockOffset ?? 0)-delta
                track.noiseClockOffset = abs(offset) < 1e-12 ? nil : offset
            }
            var previous = -1.0
            for i in track.keys.indices {
                if anchor && i == 0 { previous = 0; continue }
                let t = try time(track.keys[i].time)
                guard t-previous > 1e-9, !anchor || t < end else { throw Problem.range }
                track.keys[i].time = t
                previous = t
            }
        }
        func move(_ l:inout Layer,paired:Bool) throws {
            guard l.kind != .particle, l.stageLane?.root == nil,
                  (l.mediaSamples == nil && l.meshStage == nil) || l.stageLane?.playback != nil else { throw Problem.unsupported }
            var block = l.timelineBlock ?? TimelineBlock()
            if let lane = l.stageLane, let span = lane.span {
                guard paired || lane.playback?.window?.sound == nil else { throw Problem.compound }
                let start = try time(span.start)
                // Translate endpoints independently so a fractional-fps return move
                // round-trips both boundaries on the exact project-frame grid.
                let next = StageLane.Span(start:start,end:try time(span.end))
                guard start < end && next.valid, !paired || next.end <= end+1e-9 else { throw Problem.range }
                switch lane {
                case .video(_,let playback): l.stageLane = .video(span:next,playback:playback)
                case .mesh(_,let playback): l.stageLane = .mesh(span:next,playback:playback)
                case .note(_,let text): l.stageLane = .note(span:next,text:text)
                default: throw Problem.unsupported
                }
            } else {
                block.start = try time(block.start)
                guard block.start < end else { throw Problem.range }
            }
            for i in block.gates.indices { block.gates[i].time = try time(block.gates[i].time) }
            l.timelineBlock = block.optional
            for prop in LayerProperty.allCases { try track(&l.anim[prop]) }
            if var z = l.planeTravel { try track(&z); l.planeTravel = z }
            if l.kind == .switchLayer, l.stageLane?.playback == nil {
                let anchor = CelExposure.isTrack(l)
                try track(&l.anim.switchIndex,anchor:anchor)
            }
            if var path = l.pathFollow { try track(&path.progress); l.pathFollow = path }
            try l.effects?.mapEffectTimes { try time($0) }
            if var points = l.pointAnimation {
                for i in points.keys.indices { points.keys[i].time = try time(points.keys[i].time) }
                l.pointAnimation = points
            }
            if var mesh = l.warpCage {
                for i in mesh.keys.indices { mesh.keys[i].time = try time(mesh.keys[i].time) }
                l.warpCage = mesh
            }
            if var curves = l.curvers {
                for i in curves.indices {
                    for j in curves[i].keys.indices { curves[i].keys[j].time = try time(curves[i].keys[j].time) }
                    if var source = curves[i].axisKeys {
                        for j in source.indices { source[j].time = try time(source[j].time) }
                        curves[i].axisKeys = source
                    }
                }
                l.curvers = curves
            }
            guard var art = l.art, art.hasInk || l.hasPaintKeys || art.hasArtTracks else { return }
            for i in art.shapes.indices {
                if var radius = art.shapes[i].liquidRadiusTrack {
                    try track(&radius); art.shapes[i].liquidRadiusTrack = radius
                }
                if var depth = art.shapes[i].paintOrderTrack {
                    try track(&depth); art.shapes[i].paintOrderTrack = depth
                }
                if var style = art.shapes[i].paintStyle, !style.keys.isEmpty {
                    // A shared gradient cannot be moved on just one instance.
                    guard style.keys.first?.time == (l.timelineBlock?.start ?? 0)-delta else { throw Problem.unsupported }
                    for j in style.keys.indices { style.keys[j].time = try time(style.keys[j].time) }
                    art.shapes[i].paintStyle = style
                }
                if var ink = art.shapes[i].ink {
                    guard !ink.usesTimeNoise else { throw Problem.unsupported }
                    if var keys = ink.brushKeys {
                        for j in keys.indices { keys[j].time = try time(keys[j].time) }
                        ink.brushKeys = keys
                    }
                    for j in ink.keys.indices { ink.keys[j].time = try time(ink.keys[j].time) }
                    for j in ink.stops.indices {
                        if let value = ink.stops[j].time { ink.stops[j].time = try time(value) }
                    }
                    art.shapes[i].ink = ink
                }
            }
            l.art = art
        }
    }
}
