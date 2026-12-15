import Foundation

/// The native SwitchLayer channel and MohoSwitch1 data files name *direct*
/// sublayers. Never infer their index from render order or a global name.
/// Empty vector cels are real choices; they must survive a round trip.
enum MohoSwitch {
    enum Failure: LocalizedError {
        case name, missing, range, syntax, driven, invalid, limit
        var errorDescription: String? {
            switch self {
            case .name: return "切换组子层重名、为空或名称不规范，无法按名称唯一匹配。"
            case .missing: return "切换键指向不存在的子层。请核对切换组与子层名称。"
            case .range: return "切换帧须在当前片长内，按帧号递增且不能重复。"
            case .syntax: return "需要 UTF-8 的 MohoSwitch1 文件，每行包含帧号和子层名称。"
            case .driven: return "请先解除换画静音，或将动作、外部引用、媒体、智能骨骼驱动的轨转换为本地普通切换轨。"
            case .invalid: return "切换轨结构、子层或关键帧无效，未写入。"
            case .limit: return "切换表过大。最多 4,000 个切点、1,024 个子层、1 MiB 数据。"
            }
        }
    }

    static let maxBytes = 1_048_576
    static let maxKeys = 4_000
    struct Entry: Equatable {
        let frame: Int
        let name: String
    }
    struct Preview {
        let base: Project
        let target: UUID
        let project: Project
        let rows: [Entry]
        var oldCount: Int { base.layer(target)?.anim.switchIndex.keys.count ?? 0 }

        func checked(against live: Project) throws -> Project {
            guard base == live else { throw MohoExchange.Problem.changed }
            return project
        }
    }

    static func validName(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 128 && s.utf8.count <= 512 &&
        s == s.trimmingCharacters(in: .whitespacesAndNewlines) &&
        s.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
    }

    static func index(_ names: [String]) throws -> [String: Int] {
        guard !names.isEmpty, names.count <= 1_024 else { throw Failure.limit }
        var map = [String: Int]()
        for (i, name) in names.enumerated() {
            guard validName(name), map.updateValue(i, forKey: name) == nil else { throw Failure.name }
        }
        return map
    }

    /// Accept a key at frame zero only from the project format. Carry the last
    /// pre-roll value to the visible start. Preserve repeated exposures, not
    /// just changes in value, because animators move and reuse individual keys.
    static func track(_ rows: [Entry], names: [String], first: Int, last: Int, fps: Int, denominator: Int? = nil) throws -> Track {
        let clock = FrameClock(nominal:fps,denominator:denominator)
        let map = try index(names)
        var start = 0, keys = [Keyframe]()
        for row in rows {
            guard let i = map[row.name] else { throw Failure.missing }
            if row.frame <= first { start = i }
            else if row.frame <= last {
                keys.append(Keyframe(time: clock.seconds(row.frame-first), value: Double(i), easing: .linear))
            }
        }
        keys.insert(Keyframe(time: 0, value: Double(start), easing: .linear), at: 0)
        return Track(defaultValue: Double(start), isDiscrete: true, keys: keys)
    }

    /// A cut between frames first affects the following visible frame. Do not
    /// round it backwards. Last edit wins when several cuts land on one frame.
    static func entries(_ t: Track, names: [String], fps: Int, end: Int,
                        exact: Bool, denominator: Int? = nil) throws -> (rows: [Entry], sampled: Bool) {
        let clock = FrameClock(nominal:fps,denominator:denominator)
        guard t.isDiscrete, t.modifier == nil else { throw Failure.driven }
        guard t.keys.count <= (exact ? maxKeys : 16_383) else { throw Failure.limit }
        func choice(_ value: Double) throws -> String {
            guard let i = Int(exactly: value), names.indices.contains(i) else { throw Failure.invalid }
            return names[i]
        }
        var rows = [Entry(frame: 1, name: try choice(t.defaultValue))]
        if t.isMuted {
            // A plain switch table cannot encode a dormant editable curve.
            // For project export only, bake the single visible setup choice.
            guard !exact else { throw Failure.driven }
            return (rows, false)
        }
        var previous = -1.0, sampled = false
        for k in t.keys {
            guard k.time.isFinite, k.time >= 0, k.time > previous, k.time < 1_000_000 else { throw Failure.invalid }
            previous = k.time
            let f = k.time * clock.rate
            var slot = Int(f.rounded(.down))
            if clock.seconds(slot) < k.time { slot += 1 }
            if slot > 0 && clock.seconds(slot-1) >= k.time { slot -= 1 }
            if clock.seconds(slot) != k.time || slot >= end {
                if exact { throw Failure.range }
                sampled = true
                if slot >= end { continue }
            }
            let row = Entry(frame: slot + 1, name: try choice(k.value))
            if rows.last?.frame == row.frame { rows[rows.count - 1] = row }
            else { rows.append(row) }
        }
        guard !exact || rows.count <= maxKeys else { throw Failure.limit }
        return (rows, sampled)
    }

    private static func target(_ p: Project, _ id: UUID) throws -> (Int, [String], Int) {
        guard (1...240).contains(p.fps), p.duration.isFinite, p.duration > 0, p.duration <= 86_400,
              let i = p.layerIndex(id), p.layers[i].kind == .switchLayer else { throw Failure.invalid }
        let l = p.layers[i]
        guard l.mediaSamples == nil, l.meshStage == nil, l.anim.switchIndex.isDiscrete, !l.anim.switchIndex.isMuted,
              l.anim.switchIndex.modifier == nil, l.stageLane == nil,
              !l.tags.contains(where: { $0.hasPrefix("animuse:linked:") }),
              !p.linkedSceneList.contains(where: { $0.layers.values.contains(id) }),
              !p.smartBoneList.contains(where: { $0.enabled && $0.targets.contains { $0.kind == .layerSwitch && $0.targetID == id } })
        else { throw Failure.driven }
        let referenced = Set(p.actionInstanceList.filter { !$0.muted && $0.weight >= 0.5 }.map(\.clipID))
        guard !p.actionList.contains(where: { referenced.contains($0.id) && $0.layers[id]?.switchIndex.isEmpty == false })
        else { throw Failure.driven }
        let children = p.layers.filter { $0.parentID == id }
        guard (1...1024).contains(l.childIDs.count), l.childIDs.count == children.count,
              Set(l.childIDs) == Set(children.map(\.id)), Set(l.childIDs).count == l.childIDs.count else { throw Failure.invalid }
        let names = l.childIDs.compactMap { p.layer($0)?.name }
        _ = try index(names)
        return (i, names, max(1, Int(ceil(p.duration * p.frameRate - 1e-8))))
    }

    static func export(_ p: Project, target id: UUID) throws -> Data {
        let (i, names, end) = try target(p, id)
        let list = try entries(p.layers[i].anim.switchIndex, names: names, fps: p.fps, end: end, exact: true,denominator:p.frameRateDenominator)
        let text = "MohoSwitch1\n" + list.rows.map { "\($0.frame) \($0.name)\n" }.joined()
        guard text.utf8.count <= maxBytes else { throw Failure.limit }
        return Data(text.utf8)
    }

    static func preview(_ data: Data, in p: Project, target id: UUID) throws -> Preview {
        guard data.count <= maxBytes else { throw Failure.limit }
        let (i, names, end) = try target(p, id)
        guard var text = String(data: data, encoding: .utf8) else { throw Failure.syntax }
        if text.first == "\u{feff}" { text.removeFirst() }
        // Normalize CRLF first; Swift treats CRLF as a single Character.
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n")
        guard lines.first == "MohoSwitch1", lines.count > 1 else { throw Failure.syntax }
        guard lines.count <= maxKeys + 1 else { throw Failure.limit }
        var rows = [Entry]()
        for line in lines.dropFirst() {
            let fields = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.count == 2, fields[0].utf8.allSatisfy({ (48...57).contains($0) }),
                  let frame = Int(fields[0]) else { throw Failure.syntax }
            let name = fields[1].trimmingCharacters(in: .whitespaces)
            guard validName(name) else { throw Failure.syntax }
            guard frame > (rows.last?.frame ?? 0), frame <= end else { throw Failure.range }
            rows.append(Entry(frame: frame, name: name))
        }
        var draft = p
        let new = try track(rows, names: names, first: 1, last: end, fps: p.fps,denominator:p.frameRateDenominator)
        guard new.keys.count <= maxKeys else { throw Failure.limit }
        draft.layers[i].anim.switchIndex = new
        try ProjectFile.validate(draft)
        return Preview(base: p, target: id, project: draft, rows: rows)
    }

    static func load(_ url: URL, in p: Project, target id: UUID) throws -> Preview {
        guard url.isFileURL, url.pathExtension.lowercased() == "dat" else { throw Failure.syntax }
        #if canImport(Darwin)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #endif
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize,
              (1...maxBytes).contains(size) else { throw Failure.limit }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: maxBytes + 1) ?? Data()
        guard bytes.count == size else { throw Failure.syntax }
        return try preview(bytes, in: p, target: id)
    }
}

extension MohoReader {
    func restoreSwitch(_ obj: Obj, at index: Int, children: [Int]) throws {
        guard !children.isEmpty else { notes.insert("空切换组没有可选画稿。"); return }
        let names = children.map { project.layers[$0].name }
        if !(obj["switch_data"] as? String ?? "").isEmpty {
            notes.insert("不访问外部切换表或音轨，只读取工程内已记录的切换键。")
        }
        var rows = [MohoSwitch.Entry]()
        if let value = obj["switch_keys"] {
            guard let raw = value as? Obj, raw["type"] as? String == "String",
                  let times = raw["when"] as? [Int], let vals = raw["val"] as? [String],
                  times.count == vals.count, times.count <= 16_384 else { throw Problem.malformed }
            var prior = -1
            for (t, name) in zip(times, vals) where t >= 0 {
                guard t > prior, t <= 2_000_000 else { throw Problem.malformed }
                prior = t
                if t == 0 && name.isEmpty { continue }
                guard MohoSwitch.validName(name) else { throw Problem.malformed }
                if t <= last { rows.append(.init(frame: t, name: name)) }
                if raw["mute"] as? Bool == true { break }
            }
        }
        if rows.isEmpty { notes.insert("切换组没有可解析的主时间线键，默认第一项。") }
        let track = try MohoSwitch.track(rows, names: names, first: first, last: last, fps: project.fps,denominator:project.frameRateDenominator)
        keysLeft -= track.keys.count
        guard keysLeft >= 0 else { throw Problem.limit }
        project.layers[index].anim.switchIndex = track
        if obj["switch_interpolation"] as? Bool == true {
            let group = project.layers[index]
            if VectorSwitchInterpolation.compatibleChildren(group, children.map { project.layers[$0] }) {
                project.layers[index].switchChildInterpolation = true
            } else {
                notes.insert("切换组子画稿不能安全补间，只保留原有切换键。")
            }
        }
        if obj["frame_by_frame"] as? Bool == true {
            if children.count <= 500, track.keys.count <= MohoSwitch.maxKeys,
               children.allSatisfy({ project.layers[$0].kind == .vector }) {
                project.layers[index].tags.append(CelExposure.rootTag)
                for i in children { project.layers[i].tags.append(CelExposure.drawingTag) }
            } else {
                notes.insert("逐帧组含非矢量子层或超出画格编辑上限，保留为普通切换组。")
            }
        }
    }
}

extension MohoWriter {
    func switchLayer(_ obj: inout Obj, _ layer: Layer, _ source: [Obj]) throws {
        guard !source.isEmpty else {
            notes.insert("没有子层的切换组导出为普通空组。")
            return
        }
        var byID = [UUID: Obj]()
        for child in source {
            guard let raw = child["uuid"] as? String, let id = UUID(uuidString: raw),
                  byID.updateValue(child, forKey: id) == nil else { throw MohoSwitch.Failure.invalid }
        }
        guard layer.childIDs.count == byID.count, Set(layer.childIDs) == Set(byID.keys) else {
            throw MohoSwitch.Failure.invalid
        }
        var children = [Obj](), names = [String](), used = Set<String>()
        for id in layer.childIDs {
            guard var child = byID[id], let raw = child["name"] as? String else { throw MohoSwitch.Failure.invalid }
            var name = raw
            if !MohoSwitch.validName(name) || used.contains(name) {
                name = "Cel \(children.count + 1)"
                while used.contains(name) { name += "_" }
                guard MohoSwitch.validName(name) else { throw MohoSwitch.Failure.name }
                notes.insert("切换组重名、空名或无效子层名已在副本中改为唯一名称；原工程未改。")
                child["name"] = name
            }
            used.insert(name)
            children.append(child); names.append(name)
        }
        let list = try MohoSwitch.entries(layer.anim.switchIndex, names: names, fps: p.fps, end: end, exact: false,denominator:p.frameRateDenominator)
        if layer.anim.switchIndex.isMuted { notes.insert("静音的换画轨只写入默认画稿，原键保留在 Animuse 工程。") }
        if list.sampled { notes.insert("非整帧的切换点按下一张可见帧取样，片尾以外的键不写入。") }
        samplesLeft -= list.rows.count + 1
        guard samplesLeft >= 0 else { throw Problem.limit }
        let values = list.rows.map(\.name)
        guard let rest = Int(exactly: layer.anim.switchIndex.defaultValue), names.indices.contains(rest) else {
            throw MohoSwitch.Failure.invalid
        }
        obj["type"] = "SwitchLayer"
        obj["layers"] = children
        obj["frame_by_frame"] = CelExposure.isTrack(layer)
        obj["previewAlignment"] = 0
        obj["switch_data"] = ""
        let interpolation = layer.switchChildInterpolation == true && !list.sampled && !layer.anim.switchIndex.isMuted &&
            VectorSwitchInterpolation.compatibleChildren(layer, layer.childIDs.compactMap { p.layer($0) })
        obj["switch_interpolation"] = interpolation
        if layer.switchChildInterpolation == true && !interpolation {
            notes.insert("切换组含非整帧键、静音或不兼容画稿，Moho 副本只写入可见切换键。")
        }
        obj["switch_keys"] = channel("String", [0] + list.rows.map(\.frame), [names[rest]] + values)
        obj["skeleton"] = ["type": "Skeleton", "binding_mode": 1, "bones": [], "bones_groups": []] as Obj
    }
}
