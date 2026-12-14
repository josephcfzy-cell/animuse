import Foundation

/// Authored data, not interpolated samples. Display, local search, the reviewed
/// AI cursor and the touch cursor use the same 1-based row/event numbering.
/// No file loading, transcript inspection, clip synthesis or project writes.
enum TimelineFinder {
    enum Family: String, CaseIterable, Identifiable {
        case all = "全部", bone = "骨骼", layer = "图层", camera = "相机", exposure = "曝光"
        case audio = "音频", video = "视频", mesh = "三维", note = "注记", marker = "标记"
        case points = "节点", paint = "绘制", action = "动作", rig = "视角", block = "显隐"
        var id: String { rawValue }
    }

    struct Query: Equatable {
        var family: Family = .all
        var text = ""
        var valid: Bool {
            text.utf8.count <= 128 && text == text.trimmingCharacters(in: .whitespacesAndNewlines) &&
            text.rangeOfCharacter(from:.controlCharacters) == nil &&
            text.range(of:#"[\u202A-\u202E\u2066-\u2069]"#,options:.regularExpression) == nil
        }
        var title: String { family.rawValue + (text.isEmpty ? "" : " · " + text) }
    }
    struct Window: Identifiable, Equatable {
        let id = UUID()
        let epoch: UUID
        let query: Query
        let page: Int
        let row: Int?
        let event: Int?
    }
    struct Event: Equatable {
        let start: Double
        let end: Double?
        let detail: String
        init(_ start: Double, _ detail: String, end: Double? = nil) {
            self.start = start; self.detail = detail; self.end = end
        }
        func position(in p: Project) -> String {
            func label(_ time:Double) -> String {
                let f = time * p.frameClock.rate
                if abs(f.rounded()-f) < 1e-7 { return String(format:"%.0f",f) }
                return String(format:"%.4f",f)
            }
            let at = label(start)
            if let end { return "\(at)–\(label(end)) 帧" }
            return at + " 帧"
        }
    }
    struct Row: Identifiable, Equatable {
        let id: String
        let family: Family
        let name: String
        let muted: Bool
        let events: [Event]
        var title: String { "\(family.rawValue) · \(name)" + (muted ? " · 静音" : "") }
        func event(_ number:Int) -> Event? {
            (1...Int.max).contains(number) && number <= events.count ? events[number-1] : nil
        }
        // Binary search preserves subframe stops, including two keys sharing
        // a displayed frame. At an exact half, prefer the earlier event.
        func nearest(_ t:Double, keeping ordinal:Int? = nil) -> Int {
            if let ordinal, event(ordinal)?.start == t { return ordinal }
            var l = 0, r = events.count
            while l < r {
                let m = (l+r)/2
                if events[m].start < t { l = m+1 } else { r = m }
            }
            guard l < events.count else { return events.count }
            if l > 0, t-events[l-1].start <= events[l].start-t { return l }
            return l+1
        }
    }
    struct Result {
        let query: Query
        let rows: [Row]
        static let pageSize = 8
        var pages: Int { max(1, (rows.count + Self.pageSize - 1)/Self.pageSize) }
        func indices(_ page:Int) -> Range<Int> {
            guard (1...pages).contains(page) else { return 0..<0 }
            return (page-1)*Self.pageSize ..< min(rows.count,page*Self.pageSize)
        }
        func row(_ ordinal:Int) -> Row? { ordinal > 0 && ordinal <= rows.count ? rows[ordinal-1] : nil }
        func summary(_ page:Int, project:Project) -> String? {
            guard (1...pages).contains(page) else { return nil }
            var lines = ["轨道检索 · \(query.title) · 共 \(rows.count) 轨 · 第 \(page)/\(pages) 页（帧从 0 起）"]
            for i in indices(page) {
                let r = rows[i]
                let spots = r.events.prefix(3).map { $0.position(in: project) }.joined(separator:"、")
                lines.append("第\(i+1)轨 \(r.title) · \(r.events.count)处 · " + spots + (r.events.count > 3 ? "…" : ""))
            }
            return lines.joined(separator:"\n")
        }
    }

    private static func clean(_ text:String) -> String {
        let invalid = CharacterSet.controlCharacters.union(.newlines)
        let trimmed = String(text.prefix(80)).components(separatedBy:invalid).joined(separator:" ")
        return trimmed.replacingOccurrences(of:#"[\u202A-\u202E\u2066-\u2069]"#, with:"",options:.regularExpression)
    }
    static func search(in p: Project, query: Query) -> Result {
        guard query.valid, p.duration.isFinite, p.duration > 0 else { return Result(query:query,rows:[]) }
        let words = query.text.split(whereSeparator:\.isWhitespace).map(String.init)
        func wanted(_ family:Family) -> Bool { query.family == .all || query.family == family }
        func matches(_ value:String, _ word:String) -> Bool {
            value.range(of:word,options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive]) != nil
        }
        var rows = [Row]()
        func append(_ family:Family, _ id:String, _ name:String, _ source:@autoclosure () -> [Event],
                    muted:Bool = false, aliases:String = "") {
            guard wanted(family) else { return }
            let title = clean(name)
            let context = family.rawValue+" "+title+" "+aliases+(muted ? " 静音 muted" : "")
            let remaining = words.filter { !matches(context,$0) }
            let events = source().filter { event in
                guard (0...p.duration).contains(event.start),
                      remaining.allSatisfy({ matches(event.detail,$0) }) else { return false }
                if let end = event.end { return end.isFinite && end > event.start }
                return true
            }
            guard !events.isEmpty else { return }
            // Stable sorting also covers hand-reordered project markers.
            rows.append(Row(id:id,family:family,name:title,muted:muted,
                            events:events.sorted { $0.start < $1.start }))
        }
        func timeline(_ family: Family, _ id:String, _ name:String, _ alias:String, _ track:Track) {
            guard wanted(family), !track.keys.isEmpty else { return }
            append(family,id,name,track.keys.map { k in
                let label = k.editorialLabel.map { " · \($0.title) \($0.rawValue)" } ?? ""
                let mode = k.motion?.label(at:k.time) ?? k.easing.rawValue
                return Event(k.time,String(format:"%.5g",k.value)+" · "+mode+label)
            },muted:track.isMuted,aliases:alias)
        }
        func scalar(_ family: Family, _ channel: TimelineChannel, _ name:String, _ alias:String, _ track:Track) {
            timeline(family,channel.id,name,alias,track)
        }
        if wanted(.bone) {
            for b in p.bones {
                for prop in BoneProperty.allCases {
                    scalar(.bone,.bone(b.id,prop),b.name+" · "+prop.title,prop.rawValue+" "+(b.controlLabel ?? ""),b.anim[prop])
                }
                if let cuts = b.parentCuts {
                    append(.bone,"parent-\(b.id)",b.name+" · 父级",cuts.map { Event($0.time,$0.parentID == nil ? "释放" : "交接") })
                }
            }
        }
        var audioNames = [UUID:String]()
        let names = wanted(.exposure) ? Dictionary(p.layers.map { ($0.id,$0.name) },uniquingKeysWith:{ a,_ in a }) : [:]
        for l in p.layers {
            if wanted(.layer) {
                for prop in LayerProperty.allCases {
                    scalar(.layer,.layer(l.id,prop),l.name+" · "+prop.title,prop.rawValue,l.anim[prop])
                }
            }
            if wanted(.exposure), l.kind == .switchLayer {
                let track = l.anim.switchIndex
                let events = track.keys.enumerated().map { i,k -> Event in
                    let idx = Int(exactly:k.value) ?? -1
                    let drawing = l.childIDs.indices.contains(idx) ? names[l.childIDs[idx]].map(clean) : nil
                    let next = i+1 < track.keys.count ? min(p.duration,track.keys[i+1].time) : p.duration
                    return Event(k.time,drawing ?? "索引 \(idx)",end:next > k.time ? next : nil)
                }
                append(.exposure,"cel-\(l.id)",l.name,events,muted:track.isMuted,aliases:"切换 逐帧 switchIndex")
            }
            if let path = l.pathFollow {
                timeline(.layer,"path-\(l.id)",l.name+" · 路径跟随","progress",path.progress)
            }
            if let cage = l.warpCage {
                append(.points,"cage-\(l.id)",l.name+" · 网格",cage.keys.map { Event($0.time,$0.hold ? "保持" : $0.easing.rawValue) })
            }
            for (index,curve) in (l.curvers ?? []).enumerated() {
                append(.points,"curver-\(l.id)-\(index)",l.name+" · 弯曲器 \(index+1)",
                       curve.keys.map { Event($0.time,$0.hold ? "保持" : $0.easing.rawValue) })
            }
            if wanted(.paint), let shapes = l.art?.shapes {
                for (index,shape) in shapes.enumerated() {
                    let prefix = "paint-\(l.id)-\(index)-"
                    let name = l.name+" · 形状 \(index+1) · "
                    if let t = shape.liquidRadiusTrack { timeline(.paint,prefix+"radius",name+"融合半径","liquid",t) }
                    if let t = shape.paintOrderTrack { timeline(.paint,prefix+"order",name+"次序","order",t) }
                    if let style = shape.paintStyle {
                        append(.paint,prefix+"fill",name+"渐变",style.keys.map { Event($0.time,"填色") })
                    }
                    if let ink = shape.ink {
                        append(.paint,prefix+"ink",name+"笔画",ink.keys.map { Event($0.time,"笔宽 / 显露 · "+$0.route.label) })
                        if let keys = ink.brushKeys {
                            append(.paint,prefix+"brush",name+"手绘",keys.map { Event($0.time,"抖线 / 宽度随机 / 色彩漂移") })
                        }
                        append(.paint,prefix+"stops",name+"笔触",ink.stops.compactMap { stop in
                            stop.time.map { Event($0,"节点 \(stop.command)") }
                        })
                    }
                }
            }
            if let points = l.pointAnimation {
                append(.points,"point-\(l.id)",l.name,points.keys.map { Event($0.time,$0.hold ? "保持" : $0.easing.rawValue) })
            }
            if let block = l.timelineBlock {
                append(.block,"gate-\(l.id)",l.name,[Event(block.start,"入点")] +
                       block.gates.map { Event($0.time,$0.shown ? "显示" : "隐藏") })
            }
            if let lane = l.stageLane {
                if let id = lane.clip { audioNames[id] = l.name }
                if let span = lane.span {
                    let family:Family
                    switch lane.kind {
                    case .bone: family = .bone
                    case .video: family = .video
                    case .mesh: family = .mesh
                    case .note: family = .note
                    case .audio: continue
                    }
                    append(family,"span-\(l.id)",l.name,[Event(span.start,"区间",end:span.end)])
                }
            }
        }
        for prop in CameraProperty.allCases {
            if let track = prop.track(in:p) { scalar(.camera,.camera(prop),prop.title,prop.rawValue,track) }
        }
        if let stops = p.camera.multiplane?.photoDefocus?.irisStops {
            timeline(.camera,"camera-iris","光圈","aperture",stops)
        }
        if wanted(.audio) {
            if let master = p.audio, master.duration > 0 {
                append(.audio,"master","主声轨",[Event(0,"已发布",end:min(master.duration,p.duration))])
            }
            for (index,clip) in (p.audioArrangement?.clips ?? []).enumerated() {
                let leaf = clip.source.displayName
                let safe = !leaf.contains("/") && !leaf.contains("\\") && !leaf.contains(":")
                let label = audioNames[clip.id] ?? (safe ? leaf : "")
                let name = "片段 \(index+1) · "+label
                append(.audio,"clip-\(clip.id)",name,[Event(clip.start,"混音",end:clip.playbackEnd)],muted:clip.muted)
                if let curves = clip.automation {
                    for lane in AudioArrangement.Automation.Lane.allCases {
                        let keys = lane == .gain ? curves.gain : curves.pan
                        let changes = keys.compactMap { k -> Event? in
                            let local = Double(k.sample)/AudioArrangement.Automation.rate - clip.trimIn
                            guard local >= 0 && local < clip.length else { return nil }
                            return Event(clip.start + clip.playbackOffset(sourceSeconds:local),k.curve.title)
                        }
                        append(.audio,"mix-\(lane.rawValue)-\(clip.id)",name+" · "+lane.title,changes,muted:clip.muted)
                    }
                }
            }
            append(.audio,"voice","待配音",(p.voiceCues ?? []).map { Event($0.at,$0.voice.rawValue) })
        }
        for action in p.actionInstanceList {
            append(.action,"action-\(action.id)",action.name,[Event(action.start,"引用",end:action.end)],muted:action.muted)
        }
        for rig in p.rigSets ?? [] {
            append(.rig,"rig-\(rig.id)",rig.name,rig.switches.map { Event($0.time,"切换视角") })
        }
        append(.marker,"markers","时间标记",p.markersList.map { Event($0.time,clean($0.name)) })
        return Result(query:query,rows:rows)
    }
}
