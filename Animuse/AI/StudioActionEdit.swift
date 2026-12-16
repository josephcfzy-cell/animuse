import Foundation

/// The action library is authored data, not a motion preset: editing a source
/// changes every placement. All operations below go through PreparedPlan and
/// the same revision-bound StudioReview used by professional editor actions.
enum StudioActionEdit: String, CaseIterable, StudioOperation {
    case key = "source_key", track = "source_track", placement = "instance_action", retarget = "retarget_action"
    var title: String {
        switch self {
        case .key: return "动作源键"
        case .track: return "动作源轨"
        case .placement: return "动作引用编辑"
        case .retarget: return "重定向动作"
        }
    }
    var spec: String {
        switch self {
        case .key:
            return "target source clip, side bone|layer, text exact object, switchTo rotation|x|y|scaleX|scaleY|opacity|switchIndex, from exact LOCAL seconds. shape set|insert + value; switchIndex only: shape setDrawing|insertDrawing + hint exact child name (no value); move + to local seconds; remove; label + hint red|orange|green|blue|violet|cadetBlue|coral|pink|tan|turquoise|yellow|clear; ease + ease (bezier requires cp1x,cp1y,cp2x,cp2y). All uses change. Inspect actions first. Exact 原生端点: shape=mohoEndpoint + value; imported sparse bone X/Y only, updates derived first sample without changing setup."
        case .track:
            return "target source clip, side bone|layer, text exact object, switchTo scalar track, or switchIndex for a drawing or cel (mute/unmute only, lower action or mainline becomes visible). shape mute|unmute|none|smooth|oscillate|bounce (value decay 0..1)|noise (value amplitude, from integer seed). All uses change."
        case .placement:
            return "target exact placement. shape isolate + text NEW source (fork just this use), mute|unmute|up|down|remove, weight + value 0..1, repeat + value integer 1..64, range + from,to absolute seconds. Past 600 s only literal 动作引用 NAME 暂停|恢复|移除 on an existing in-reel placement; inspect_action_placement before and after. Does not rewrite authored mainline keys."
        case .retarget:
            return "target existing local action, text NEW name, shape bone|layer, switchTo old subtree root, hint new root. For renamed branches or Switch drawings use shape boneMap|layerMap, switchTo and hint parallel comma lists: root followed by unique descendant names, e.g. 原嘴,张口,闭口 to 侧嘴,大喊,抿唇. side proportional|absolute. Only matching hierarchy and type; other tracks keep targets. No file access."
        }
    }
    var requiredNumbers: [ActionSpec.CodingKeys] { self == .key ? [.from] : [] }
    func timed(_ mode: String) -> Bool { false }
    func requiresExactRequest(_ a: ActionSpec) -> Bool { a.shape == "remove" || a.shape == "none" || a.shape == "mohoEndpoint" }
    func detail(_ a: ActionSpec, result: String) -> String { result }
    func prerequisite(in p: Project) -> String? {
        if self == .placement { return p.actionInstanceList.isEmpty ? "needs_action_placement" : nil }
        return p.actionList.isEmpty ? "needs_source_action" : nil
    }
    func valid(_ a: ActionSpec) -> Bool {
        guard a.preset == rawValue, StudioSuite.validName(a.target) else { return false }
        var c = ActionSpec()
        c.preset = rawValue; c.target = a.target; c.shape = a.shape
        switch self {
        case .key, .track:
            guard StudioSuite.validName(a.text),
                  (a.side == "bone" && BoneProperty(rawValue:a.switchTo) != nil) ||
                  (a.side == "layer" && (LayerProperty(rawValue:a.switchTo) != nil || a.switchTo == "switchIndex"))
            else { return false }
            c.side = a.side; c.text = a.text; c.switchTo = a.switchTo
            if self == .key {
                guard (0...3600).contains(a.from) else { return false }
                c.from = a.from
                switch a.shape {
                case "mohoEndpoint":
                    guard a.side == "bone", ["x","y"].contains(a.switchTo), abs(a.value) <= 10_000_000 else { return false }
                    c.value = a.value
                case "set", "insert":
                    guard abs(a.value) <= 10_000_000 else { return false }
                    c.value = a.value
                case "setDrawing", "insertDrawing":
                    guard a.side == "layer", a.switchTo == "switchIndex", StudioSuite.validName(a.hint) else { return false }
                    c.hint = a.hint
                case "move":
                    guard (0...3600).contains(a.to) else { return false }
                    c.to = a.to
                case "remove": break
                case "label":
                    guard Keyframe.EditorialLabel(rawValue:a.hint) != nil || a.hint == "clear" else { return false }
                    c.hint = a.hint
                case "ease":
                    guard Easing(rawValue:a.ease) != nil, a.switchTo != "switchIndex" else { return false }
                    c.ease = a.ease
                    if a.ease == "bezier" {
                        guard (0...1).contains(a.cp1x), (0...1).contains(a.cp2x), abs(a.cp1y) <= 16, abs(a.cp2y) <= 16 else { return false }
                        c.cp1x = a.cp1x; c.cp1y = a.cp1y; c.cp2x = a.cp2x; c.cp2y = a.cp2y
                    }
                default: return false
                }
            } else {
                guard a.switchTo != "switchIndex" || ["mute","unmute"].contains(a.shape) else { return false }
                switch a.shape {
                case "mute", "unmute", "none", "smooth", "oscillate": break
                case "bounce":
                    guard (0...1).contains(a.value) else { return false }
                    c.value = a.value
                case "noise":
                    guard (0...10_000_000).contains(a.value), StudioSuite.integer(a.from, -999_999_999...999_999_999) else { return false }
                    c.value = a.value; c.from = a.from
                default: return false
                }
            }
        case .placement:
            switch a.shape {
            case "mute","unmute","up","down","remove": break
            case "isolate":
                guard StudioSuite.validName(a.text) else { return false }
                c.text = a.text
            case "weight":
                guard (0...1).contains(a.value) else { return false }
                c.value = a.value
            case "repeat":
                guard StudioSuite.integer(a.value,1...64) else { return false }
                c.value = a.value
            case "range":
                guard a.from >= 0, a.from < a.to, a.to <= 3600 else { return false }
                c.from = a.from; c.to = a.to
            default: return false
            }
        case .retarget:
            guard ["proportional","absolute"].contains(a.side), StudioSuite.validName(a.text),
                  a.text.count <= 64 else { return false }
            switch a.shape {
            case "bone","layer":
                guard StudioSuite.validName(a.switchTo), StudioSuite.validName(a.hint) else { return false }
            case "boneMap","layerMap":
                guard a.switchTo.utf8.count <= 4096, a.hint.utf8.count <= 4096 else { return false }
                let left = StudioSuite.names(a.switchTo), right = StudioSuite.names(a.hint)
                guard (2...64).contains(left.count), left.count == right.count,
                      left.allSatisfy(StudioSuite.validName), right.allSatisfy(StudioSuite.validName),
                      Set(left.dropFirst()).count == left.count - 1,
                      Set(right.dropFirst()).count == right.count - 1 else { return false }
            default: return false
            }
            c.text = a.text; c.side = a.side; c.switchTo = a.switchTo; c.hint = a.hint
        }
        return a == c
    }

    private static func unique<T>(_ values: [T], _ name: String, _ label: (T) -> String) throws -> T {
        let matches = values.filter { label($0).caseInsensitiveCompare(name) == .orderedSame }
        guard matches.count == 1, let match = matches.first else { throw ActionInstanceError.missing }
        return match
    }

    static func isSource(_ id:String) -> Bool {
        id == Self.key.rawValue || id == Self.track.rawValue
    }

    /// Inspection and editing must use the same unique clip, channel, and
    /// Switch eligibility. Source time is independent of the main playhead.
    func sourceRow(_ a:ActionSpec, in p:Project) throws -> (ActionClip, SourceActionRow) {
        guard Self.isSource(rawValue), valid(a) else { throw ActionInstanceError.invalidKey }
        let source = try Self.unique(p.actionList,a.target) { $0.name }
        let row: TimelineChannel
        if a.side == "bone", let property = BoneProperty(rawValue:a.switchTo) {
            let bone = try Self.unique(p.bones,a.text) { $0.name }
            row = .bone(bone.id,property)
        } else {
            let layer = try Self.unique(p.layers,a.text) { $0.name }
            if let property = LayerProperty(rawValue:a.switchTo) { row = .layer(layer.id,property) }
            else if a.switchTo == "switchIndex", layer.kind == .switchLayer, (self == .track || !CelExposure.isTrack(layer)),
                    layer.meshStage == nil, layer.mediaSamples == nil { row = .switchLayer(layer.id) }
            else { throw ActionInstanceError.invalidKey }
        }
        guard let line = source.editableRows(in:p).first(where:{ $0.channel == row }) else { throw ActionInstanceError.missing }
        return (source,line)
    }

    private func sourceEdit(_ a: ActionSpec, in p: inout Project) throws -> String {
        let (source,line) = try sourceRow(a,in:p)
        let row = line.channel
        if self == .key, a.shape == "mohoEndpoint" {
            try p.retouchSparseMohoAction(source.id,row:row,at:a.from,value:a.value)
            let count = p.actionInstanceList.filter({ $0.clipID == source.id }).count
            return line.title + " · 源内 \(a.from) 秒 · 原生端点 \(a.value)，重算派生首帧 · 同步 \(count) 处引用"
        }
        let edit: SourceActionEdit, description: String
        if self == .key {
            let time = " · 源内 \(a.from) 秒"
            let value: Double, display: String
            if a.shape == "insertDrawing" || a.shape == "setDrawing" {
                guard case .switchLayer(let id) = row, let parent = p.layer(id) else { throw ActionInstanceError.missing }
                let children = parent.childIDs.compactMap { p.layer($0) }
                let chosen = try Self.unique(children,a.hint) { $0.name }
                guard chosen.parentID == id, let index = parent.childIDs.firstIndex(of:chosen.id) else {
                    throw ActionInstanceError.missing
                }
                value = Double(index); display = "画稿「" + chosen.name + "」"
            } else { value = a.value; display = String(a.value) }
            if a.shape == "insert" || a.shape == "insertDrawing" {
                edit = .insert(Keyframe(time:a.from,value:value,easing:line.track.isDiscrete ? .linear : .easeInOut))
                description = time + " · 插入 " + display
            } else {
                let hits = line.track.keys.filter { abs($0.time - a.from) <= 1e-9 }
                guard hits.count == 1, var key = hits.first else { throw ActionInstanceError.invalidKey }
                switch a.shape {
                case "remove": edit = .remove(key.id); description = time + " · 删除键"
                case "set","setDrawing":
                    description = time + " · \(key.value) → " + display
                    key.value = value; edit = .change(key)
                case "move":
                    key.time = a.to; edit = .change(key); description = time + " → \(a.to) 秒"
                case "label":
                    key.editorialLabel = Keyframe.EditorialLabel(rawValue:a.hint)
                    edit = .change(key); description = time + " · 标签 " + (key.editorialLabel?.title ?? "清除")
                case "ease":
                    guard let easing = Easing(rawValue:a.ease) else { throw ActionInstanceError.invalidKey }
                    key.easing = easing
                    if easing == .bezier {
                        key.cp1 = Vec2(a.cp1x,a.cp1y); key.cp2 = Vec2(a.cp2x,a.cp2y)
                        description = time + " · 贝塞尔 (\(a.cp1x), \(a.cp1y)) (\(a.cp2x), \(a.cp2y))"
                    } else { description = time + " · " + easing.displayName }
                    edit = .change(key)
                default: throw ActionInstanceError.invalidKey
                }
            }
        } else {
            switch a.shape {
            case "mute","unmute": edit = .mute(a.shape == "mute"); description = a.shape == "mute" ? " · 静音" : " · 恢复"
            case "none": edit = .modifier(nil); description = " · 清除修饰器"
            case "smooth": edit = .modifier(.smooth); description = " · 平滑"
            case "oscillate": edit = .modifier(.oscillate); description = " · 往复"
            case "bounce": edit = .modifier(.bounce(decay:a.value)); description = " · 弹跳 衰减 \(a.value)"
            case "noise": edit = .modifier(.noise(amplitude:a.value,seed:Int(a.from))); description = " · 噪声 \(a.value) 种子 \(Int(a.from))"
            default: throw ActionInstanceError.invalidKey
            }
        }
        try p.editActionTrack(source.id,row:row,edit:edit)
        let count = p.actionInstanceList.filter({ $0.clipID == source.id }).count
        return line.title + description + " · 同步 \(count) 处引用，独立副本不变"
    }

    /// Reproduce just the selected native source operation on the pre-edit
    /// state. Inserts mint a fresh UUID; normalize that ID alone. This also
    /// checks untouched keys, mainline, other clips, placements and duration.
    func verifiedSourceChange(_ a:ActionSpec, before:Project, after:Project) -> Bool {
        var expected = before
        guard (try? sourceEdit(a,in:&expected)) != nil, expected != before else { return false }
        if a.shape == "insert" || a.shape == "insertDrawing" {
            guard let (source,actual) = try? sourceRow(a,in:after),
                  let (baseline,line) = try? sourceRow(a,in:expected), source.id == baseline.id,
                  actual.channel == line.channel,
                  let key = actual.track.keys.first(where:{ $0.time == a.from }),
                  let index = line.track.keys.firstIndex(where:{ $0.time == a.from }),
                  !line.track.keys.contains(where:{ $0.time != a.from && $0.id == key.id })
            else { return false }
            var clip = baseline, track = line.track
            track.keys[index].id = key.id
            switch line.channel {
            case .bone(let id,let property): clip.bones[id]?[property] = track
            case .layer(let id,let property): clip.layers[id]?[property] = track
            case .switchLayer(let id): clip.layers[id]?.switchIndex = track
            case .camera: return false
            }
            guard (try? expected.replaceActionSource(clip)) != nil else { return false }
        }
        return expected == after
    }

    static func isPlacementState(_ a:ActionSpec) -> Bool {
        a.preset == placement.rawValue && ["mute","unmute","remove"].contains(a.shape)
    }

    /// Only an existing ordinary local reference inside the document may
    /// be addressed. Linked scene playback and the source clip are read-only.
    static func placedAction(_ a:ActionSpec,in p:Project) throws -> (ActionInstance,ActionClip) {
        guard isPlacementState(a), placement.valid(a) else { throw ActionInstanceError.invalid }
        let item = try unique(p.actionInstanceList,a.target) { $0.name }
        guard item.validTiming, item.end <= p.duration,
              let clip = p.actionList.first(where:{ $0.id == item.clipID }) else { throw ActionInstanceError.invalidRange }
        return (item,clip)
    }

    static func verifiedPlacementChange(_ a:ActionSpec,before:Project,after:Project) -> Bool {
        guard let (item,_) = try? placedAction(a,in:before) else { return false }
        var expected = before
        if a.shape == "remove" {
            guard (try? expected.removeActionInstance(id:item.id)) != nil else { return false }
        } else {
            guard (try? expected.setActionInstanceMuted(id:item.id,muted:a.shape == "mute")) != nil else { return false }
        }
        return expected != before && expected == after
    }

    private func placementEdit(_ a: ActionSpec, in p: inout Project) throws -> String {
        var item = try Self.unique(p.actionInstanceList,a.target) { $0.name }
        guard let i = p.actionInstanceList.firstIndex(where: { $0.id == item.id }) else { throw ActionInstanceError.missing }
        let detail: String
        switch a.shape {
        case "isolate":
            try p.isolateActionInstance(id:item.id,name:a.text)
            return "仅此处改用独立动作源「\(a.text)」，位置与循环不变"
        case "remove": try p.removeActionInstance(id:item.id); return "移除此处引用，保留源动作"
        case "up","down":
            let j = i + (a.shape == "up" ? -1 : 1)
            guard p.actionInstanceList.indices.contains(j) else { throw ActionInstanceError.invalid }
            p.actionInstances?.swapAt(i,j)
            return "混合顺序 \(i+1) → \(j+1)"
        case "mute","unmute":
            try p.setActionInstanceMuted(id:item.id,muted:a.shape == "mute")
            return a.shape == "mute" ? "仅暂停此处引用" : "恢复此处引用"
        case "weight": item.weight = a.value; detail = "权重 \(a.value)"
        case "repeat":
            guard item.cycle == nil else { throw ActionInstanceError.invalid }
            item.repeats = Int(a.value); detail = "重复 \(Int(a.value)) 次"
        case "range":
            guard a.to <= p.duration else { throw ActionInstanceError.invalidRange }
            item.start = a.from; item.duration = a.to-a.from; detail = "区间 \(a.from)–\(a.to) 秒"
        default: throw ActionInstanceError.invalid
        }
        try p.updateActionInstance(id:item.id,name:item.name,start:item.start,duration:item.duration,weight:item.weight,repeats:item.repeats)
        return "仅此处 · " + detail
    }

    private func retarget(_ a: ActionSpec, in p: inout Project) throws -> String {
        let clip = try Self.unique(p.actionList,a.target) { $0.name }
        let map = a.shape.hasSuffix("Map")
        let from = map ? StudioSuite.names(a.switchTo) : [a.switchTo]
        let to = map ? StudioSuite.names(a.hint) : [a.hint]
        let draft = try PortableAction.retarget(clip,in:p,bone:a.shape.hasPrefix("bone"),
                                                sources:from,targets:to,scaleTranslations:a.side == "proportional")
        try PortableAction.install(draft,name:a.text,in:&p)
        let pairs = zip(from,to).map { $0.0 + " → " + $0.1 }.joined(separator:"、")
        return "新动作「\(a.text)」· " + pairs + " · " + (a.side == "proportional" ? "按骨长缩放" : "保留位移") + "，其他通道沿用原目标"
    }

    func apply(_ a: ActionSpec, at t: Double, in p: inout Project) -> (end: Double, status: String) {
        let failure = "bad " + rawValue
        guard valid(a) else { return (t,failure) }
        var next = p
        do {
            let summary: String
            switch self {
            case .key,.track: summary = try sourceEdit(a,in:&next)
            case .placement:
                if t > 600 {
                    guard t <= min(3600,p.duration) else { throw ActionInstanceError.invalidRange }
                    _ = try Self.placedAction(a,in:p)
                }
                summary = try placementEdit(a,in:&next)
            case .retarget: summary = try retarget(a,in:&next)
            }
            guard next != p else { return (t,"bad unchanged edit") }
            try next.validateActionInstances()
            p = next
            return (t,summary)
        } catch { return (t,failure) }
    }
}

extension StudioActionEdit {
    static let examples = """
    第0秒保存动作 摇摆，持续 1 秒；第2秒引用动作 摇摆 为 第二次，持续 1 秒；第4秒复制动作 摇摆
    动作源键 摇摆 骨骼 手臂 旋转 1秒 设为 35；动作源键 摇摆 骨骼 手臂 旋转 0秒 贝塞尔 0.3,0 0.7,1
    动作源轨 摇摆 图层 缎带 X 噪声 2 种子17；动作引用 第二次 独立为 慢摇；动作引用 第二次 权重 0.6
    重定向动作 摇摆 骨骼 左臂 到 右臂 为 右摇 按骨长
    重定向动作 呼喊 图层 原嘴 到 侧嘴 为 侧喊 保留位移，映射 张口=大喊、闭口=抿唇
    动作源键 侧喊 图层 侧嘴 换图 0.5秒 设为画稿 大喊
    动作源轨 侧喊 图层 侧嘴 换画 静音；动作源轨 侧喊 图层 侧嘴 换画 恢复
    """
    static func command(_ text: String) -> ActionSpec? {
        let name = #"([\p{Han}A-Za-z0-9_.·#-]{1,80})"#
        let decimal = #"(-?[0-9]{1,9}(?:\.[0-9]{1,12})?)"#
        let time = #"(?:在?第?\s*"# + decimal + #"\s*秒[，,]?\s*)?"#
        var a = ActionSpec()
        if let m = StudioPhrases.match(time + #"(?:保存动作|录制动作)\s*"# + name + #"[，,]?\s*持续\s*"# + decimal + #"\s*秒"#,text) {
            a.preset = "save_action"; a.text = m[2]; a.start = Double(m[1]) ?? 0; a.duration = Double(m[3]) ?? 0
            guard a.duration > 0 else { return nil }
            return a
        }
        if let m = StudioPhrases.match(time + #"(?:复制动作|应用动作)\s*"# + name,text) {
            a.preset = "apply_action"; a.text = m[2]; a.start = Double(m[1]) ?? 0; a.duration = 0
            return a
        }
        let base = #"动作源(键|轨)\s+"# + name + #"\s+(骨骼|图层)\s+"# + name + #"\s+"# + name + #"\s+"#
        if let m = StudioPhrases.match(base + #"(.{1,160})"#,text) {
            a.target = m[2]; a.side = m[3] == "骨骼" ? "bone" : "layer"; a.text = m[4]
            let channels = ["旋转":"rotation","X":"x","Y":"y","横向缩放":"scaleX","纵向缩放":"scaleY","不透明度":"opacity","换图":"switchIndex","换画":"switchIndex","画格":"switchIndex"]
            a.switchTo = channels[m[5]] ?? m[5]
            if m[1] == "键" {
                a.preset = Self.key.rawValue
                guard let k = StudioPhrases.match(decimal + #"\s*秒\s*(.+)"#,m[6]), let seconds = Double(k[1]) else { return nil }
                a.from = seconds
                let tail = k[2]
                if let x = StudioPhrases.match(#"原生端点\s*"# + decimal,tail), let v = Double(x[1]),
                   a.side == "bone", ["x","y"].contains(a.switchTo) {
                    a.shape = "mohoEndpoint"; a.value = v
                } else if let x = StudioPhrases.match(#"(设为|插入)\s*画稿\s*"# + name,tail) {
                    guard a.side == "layer", a.switchTo == "switchIndex" else { return nil }
                    a.shape = x[1] == "设为" ? "setDrawing" : "insertDrawing"; a.hint = x[2]
                } else if let x = StudioPhrases.match(#"(设为|插入|移至|移到)\s*"# + decimal + #"\s*(秒)?"#,tail), let v = Double(x[2]) {
                    a.shape = x[1] == "设为" ? "set" : x[1] == "插入" ? "insert" : "move"
                    if a.shape == "move" { a.to = v } else if x[3].isEmpty { a.value = v } else { return nil }
                } else if tail == "删除" { a.shape = "remove" }
                else if let x = StudioPhrases.match(#"标记\s*(红|橙|绿|蓝|紫|军蓝|珊瑚|粉|棕褐|青绿|黄|清除)色?"#,tail) {
                    a.shape = "label"; a.hint = Keyframe.EditorialLabel.allCases.first(where:{ $0.title == x[1] })?.rawValue ?? "clear"
                } else if let x = StudioPhrases.match(#"缓动\s*"# + name,tail) {
                    a.shape = "ease"; a.ease = ["线性":"linear","缓入":"easeIn","缓出":"easeOut","缓入缓出":"easeInOut"][x[1]] ?? x[1]
                    guard a.ease != "bezier" else { return nil }
                } else if let x = StudioPhrases.match(#"贝塞尔\s*"# + [decimal,decimal].joined(separator:"[,，]") + #"\s+"# + [decimal,decimal].joined(separator:"[,，]"),tail) {
                    a.shape = "ease"; a.ease = "bezier"
                    a.cp1x = Double(x[1]) ?? -1; a.cp1y = Double(x[2]) ?? 17; a.cp2x = Double(x[3]) ?? -1; a.cp2y = Double(x[4]) ?? 17
                } else { return nil }
            } else {
                a.preset = Self.track.rawValue
                if let mode = ["静音":"mute","恢复":"unmute","清除修饰器":"none","平滑":"smooth","往复":"oscillate"][m[6]] { a.shape = mode }
                else if let x = StudioPhrases.match(#"弹跳\s*"# + decimal,m[6]) { a.shape = "bounce"; a.value = Double(x[1]) ?? -1 }
                else if let x = StudioPhrases.match(#"噪声\s*"# + decimal + #"\s+种子\s*(-?[0-9]{1,9})"#,m[6]) {
                    a.shape = "noise"; a.value = Double(x[1]) ?? -1; a.from = Double(x[2]) ?? 0
                } else { return nil }
            }
            return a
        }
        if let m = StudioPhrases.match(#"动作引用\s+"# + name + #"\s+(.{1,112})"#,text) {
            a.preset = Self.placement.rawValue; a.target = m[1]
            if let mode = ["暂停":"mute","恢复":"unmute","上移":"up","下移":"down","移除":"remove"][m[2]] { a.shape = mode }
            else if let x = StudioPhrases.match(#"独立为\s*"# + name,m[2]) { a.shape = "isolate"; a.text = x[1] }
            else if let x = StudioPhrases.match(#"(权重|重复)\s*"# + decimal,m[2]) {
                a.shape = x[1] == "权重" ? "weight" : "repeat"; a.value = Double(x[2]) ?? -1
            } else if let x = StudioPhrases.match(#"区间\s*"# + decimal + #"秒到"# + decimal + #"秒"#,m[2]) {
                a.shape = "range"; a.from = Double(x[1]) ?? -1; a.to = Double(x[2]) ?? -1
            } else { return nil }
            return a
        }
        if let m = StudioPhrases.match(#"重定向动作\s+"# + name + #"\s+(骨骼|图层)\s+"# + name + #"\s+到\s+"# + name + #"\s+为\s+"# + name + #"\s+(按骨长|保留位移)(?:[，,]?\s*映射\s+(.+))?"#,text) {
            a.preset = Self.retarget.rawValue; a.target = m[1]; a.shape = m[2] == "骨骼" ? "bone" : "layer"
            a.switchTo = m[3]; a.hint = m[4]; a.text = m[5]; a.side = m[6] == "按骨长" ? "proportional" : "absolute"
            if !m[7].isEmpty {
                a.shape += "Map"
                for item in StudioSuite.names(m[7]) {
                    guard let pair = StudioPhrases.match(name + #"\s*(?:=|→|对应)\s*"# + name,item) else { return nil }
                    a.switchTo += "," + pair[1]; a.hint += "," + pair[2]
                }
            }
            return Self.retarget.valid(a) ? a : nil
        }
        return nil
    }

    static func preview(_ a: ActionSpec, in p: Project) -> Double? {
        let candidates: [ActionInstance]
        switch StudioActionEdit(rawValue:a.preset) {
        case .placement: candidates = p.actionInstanceList.filter { $0.name.caseInsensitiveCompare(a.target) == .orderedSame }
        case .key, .track:
            guard let source = p.actionList.first(where: { $0.name.caseInsensitiveCompare(a.target) == .orderedSame }) else { return nil }
            candidates = p.actionInstanceList.filter { $0.clipID == source.id && !$0.muted }
        default: return nil
        }
        guard let first = candidates.first else { return nil }
        return min(p.duration,first.start + first.duration * 0.5 / Double(first.repeats))
    }
}

extension StudioActionEdit {
    /// Sanitize *names* independently. The formatted native row title uses
    /// " / " as a separator; redacting it wholesale used to hide every name.
    static func rowTitle(_ row:SourceActionRow,in p:Project) -> String {
        switch row.channel {
        case let .bone(id,key): return "骨骼 · " + StudioDiscovery.label(p.bone(id)?.name ?? "—") + " · " + key.title
        case let .layer(id,key): return "图层 · " + StudioDiscovery.label(p.layer(id)?.name ?? "—") + " · " + key.title
        case let .switchLayer(id):
            guard let layer = p.layer(id) else { return "换图 · —" }
            let display = drawings(layer,in:p) ?? ("换图 · " + StudioDiscovery.label(layer.name))
            guard let first = row.track.keys.first, first.time > 1e-9,
                  let index = Int(exactly:row.track.defaultValue), layer.childIDs.indices.contains(index),
                  let held = p.layer(layer.childIDs[index]) else { return display }
            return display + " · 起始保持「" + StudioDiscovery.label(held.name) + "」"
        case .camera: return "摄影机"
        }
    }

    static func drawings(_ layer:Layer,in p:Project) -> String? {
        guard layer.kind == .switchLayer, !CelExposure.isTrack(layer),
              layer.meshStage == nil, layer.mediaSamples == nil else { return nil }
        let labels = layer.childIDs.prefix(16).enumerated().map { index,id -> String in
            let child = p.layer(id)
            return "\(index):" + StudioDiscovery.label(child?.name ?? "—")
        }
        return "换图 · " + StudioDiscovery.label(layer.name) + " · " + labels.joined(separator:"、") +
            (layer.childIDs.count > labels.count ? "…" : "")
    }
}
