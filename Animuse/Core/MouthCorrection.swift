import Foundation

/// Patch the same switch holds sampled by Pose and every exporter. Inputs use
/// zero-based project frames; the right boundary is exclusive. A retake never
/// infers dialogue from the master mix unless the operator explicitly asks.
enum MouthCorrection {
    static let limit = 6_000

    enum Mode: String, CaseIterable {
        case variant, silence, pinyin, english, levels, shift
        var label: String {
            switch self {
            case .variant: return "指定口型"
            case .silence: return "闭口"
            case .pinyin: return "中文 / 拼音"
            case .english: return "英文"
            case .levels: return "按音量重算"
            case .shift: return "前后挪动"
            }
        }
    }
    struct Command {
        let layerID: UUID
        let startFrame: Int
        let frameCount: Int
        let mode: Mode
        let text: String
        /// Maps closed/small/open/wide to actual switch children. If absent,
        /// use factory names first, then positional slots on a custom switch.
        var slots: [Int]? = nil
        /// Optional local energy mask; speech occupies only voiced frames.
        var voiced: [Bool]? = nil
    }
    enum Problem: LocalizedError {
        case target, driven, frames, shape, phrase, space, levels, shift, stale, missing
        var errorDescription: String? {
            switch self {
            case .target: return "请选择本工程中有至少两张子图的普通切换组。不能写入画格、视频、网格或引用轨。"
            case .driven: return "切换通道由动作、智能骨骼或修改器驱动。请先停用驱动或更换选区。"
            case .frames: return "请选择片尾以内的 1 到 6000 帧，首帧为 0。"
            case .shape: return "请指定唯一的子图名或从 0 起的编号，并检查口型映射。"
            case .phrase: return "请输入中文、无声调拼音或英语单词，最多 256 字。"
            case .space: return "有声帧不足以保留全部口型，请扩大选区、减少字数或调低静音门限。"
            case .levels: return "每帧应有一个 0–3 的音量级别。"
            case .shift: return "挪动量应为非零整数，绝对值须小于选区帧数。"
            case .stale: return "工程已有变化，请重新打开口型校正。"
            case .missing: return "所选范围没有可分析的主音轨，请先导入或应用混音。"
            }
        }
    }

    static func totalFrames(_ p: Project) -> Int {
        guard (1...240).contains(p.frameRate), p.duration > 0, p.duration <= 86_400 else { return 0 }
        return p.frameClock.count(seconds: p.duration) ?? 0
    }

    static func isCandidate(_ layer: Layer) -> Bool {
        layer.kind == .switchLayer && layer.childIDs.count >= 2 && !CelExposure.isTrack(layer)
            && layer.mediaSamples == nil && layer.meshStage == nil && layer.stageLane == nil
            && !layer.tags.contains(where: { $0.hasPrefix("animuse:linked:") })
    }

    static func defaultSlots(_ names: [String]) -> [Int] {
        ["mouth_closed", "mouth_small", "mouth_open", "mouth_wide"].enumerated().map { i, name in
            names.firstIndex(of: name) ?? min(i, max(0, names.count - 1))
        }
    }

    /// Linear RMS to dBFS gate, then four relative levels. Never turn
    /// digital silence into speech. Do not normalize an unrelated loud shot.
    static func energy(rms: [Double], startFrame: Int, frameCount: Int, gateDB: Double) throws -> String {
        guard (1...limit).contains(frameCount), rms.indices.contains(startFrame),
              (-90...0).contains(gateDB) else { throw Problem.missing }
        let gate = pow(10, gateDB / 20)
        let slice = rms.dropFirst(startFrame).prefix(frameCount)
        guard slice.allSatisfy({ $0.isFinite && $0 >= 0 }) else { throw Problem.missing }
        let peak = max(gate, slice.max() ?? 0)
        let levels: [UInt8] = slice.map { v in
            if v < gate { return 48 }
            let ratio = v / peak
            return ratio < 0.34 ? 49 : ratio < 0.62 ? 50 : 51
        }
        return String(decoding: levels, as: UTF8.self) + String(repeating: "0", count: frameCount - levels.count)
    }

    private static func validate(layer: Layer, range: Range<Int>, project p: Project) throws {
        let id = layer.id, track = layer.anim.switchIndex
        guard isCandidate(layer), track.isDiscrete,
              !p.linkedSceneList.contains(where: { $0.layers.values.contains(id) || $0.groupID == id }),
              Set(layer.childIDs).count == layer.childIDs.count else { throw Problem.target }
        guard track.modifier == nil,
              layer.smartChannels?.contains(where: { $0.property == .layerSwitch }) != true,
              !p.smartBoneList.contains(where: { $0.enabled && $0.targets.contains {
                  $0.kind == .layerSwitch && $0.targetID == id
              } }) else { throw Problem.driven }
        let start = p.frameClock.seconds(range.lowerBound)
        let end = p.frameClock.seconds(range.upperBound)
        func check(_ clips: [ActionClip], _ items: [ActionInstance]) throws {
            for item in items where !item.muted && item.weight >= 0.5 && item.start < end && item.end.nextUp >= start {
                if let clip = clips.first(where: { $0.id == item.clipID }),
                   clip.layers[id]?.switchIndex.isEmpty == false { throw Problem.driven }
            }
        }
        try check(p.actionList, p.actionInstanceList)
        for link in p.linkedSceneList {
            if let play = link.actionPlayback { try check(play.clips, play.instances) }
        }
        func valid(_ v: Double) -> Bool { Int(exactly: v).map(layer.childIDs.indices.contains) == true }
        guard valid(track.defaultValue) else { throw Problem.shape }
        var previous = -Double.infinity
        for k in track.keys {
            guard k.time.isFinite, k.time > previous, valid(k.value) else { throw Problem.shape }
            previous = k.time
        }
    }

    private static func shapes(_ c: Command, original: [Int], names: [String]) throws -> [Int] {
        let slots = c.slots ?? defaultSlots(names)
        guard slots.count == 4, slots.allSatisfy(names.indices.contains) else { throw Problem.shape }
        let count = c.frameCount
        if c.voiced != nil && c.mode != .pinyin && c.mode != .english { throw Problem.levels }
        switch c.mode {
        case .variant:
            guard !c.text.isEmpty, c.text.utf8.count <= 512 else { throw Problem.shape }
            let matches = names.indices.filter { names[$0] == c.text }
            let slot = Int(c.text) ?? (matches.count == 1 ? matches[0] : -1)
            guard names.indices.contains(slot) else { throw Problem.shape }
            return [Int](repeating: slot, count: count)
        case .silence:
            guard c.text.isEmpty else { throw Problem.shape }
            return [Int](repeating: slots[0], count: count)
        case .levels:
            guard c.text.utf8.count == count, c.text.utf8.allSatisfy({ (48...51).contains($0) }) else {
                throw Problem.levels
            }
            return c.text.utf8.map { slots[Int($0 - 48)] }
        case .shift:
            guard let n = Int(c.text), n != 0, n > -count, n < count else { throw Problem.shift }
            return original.indices.map { original.indices.contains($0 - n) ? original[$0 - n] : slots[0] }
        case .pinyin, .english:
            guard c.text.utf8.count <= 1024, c.text.count <= 256 else { throw Problem.phrase }
            var s = c.text.lowercased()
            if c.mode == .pinyin {
                // Existing Speech output uses the same tone-less syllables.
                s = s.applyingTransform(.toLatin, reverse: false) ?? s
                s = s.applyingTransform(.stripCombiningMarks, reverse: false) ?? s
            }
            let words = s.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }).map(String.init)
            guard !words.isEmpty, words.allSatisfy({ word in
                word.utf8.allSatisfy { (97...122).contains($0) }
            }) else { throw Problem.phrase }
            let sequence = words.flatMap { word in
                c.mode == .pinyin ? Visemes.sequence(forWord: word) : Visemes.index(forEnglishWord: word)
            }
            let mask = c.voiced ?? [Bool](repeating: true, count: count)
            guard mask.count == count else { throw Problem.levels }
            let active = mask.filter { $0 }.count
            guard !sequence.isEmpty, active >= sequence.count else { throw Problem.space }
            var i = 0
            return mask.map { voiced in
                guard voiced else { return slots[0] }
                defer { i += 1 }
                return slots[sequence[i * sequence.count / active]]
            }
        }
    }

    struct Preview {
        let layerIndex: Int
        let original: [Int]
        let proposed: [Int]
        let changed: Int
    }

    static func preview(_ c: Command, in p: Project) throws -> Preview {
        try preview(layerID:c.layerID,startFrame:c.startFrame,count:c.frameCount,in:p) { original,names in
            try shapes(c,original:original,names:names)
        }
    }

    private static func preview(layerID: UUID, startFrame: Int, count: Int, in p: Project,
                                choose: ([Int],[String]) throws -> [Int]) throws -> Preview {
        let total = totalFrames(p)
        guard (1...limit).contains(count), startFrame >= 0, startFrame <= total-count else { throw Problem.frames }
        let span = startFrame..<(startFrame+count)
        guard let i = p.layerIndex(layerID) else { throw Problem.target }
        let layer = p.layers[i]
        try validate(layer: layer, range: span, project: p)
        let names = try layer.childIDs.map { id -> String in
            guard let child = p.layer(id), child.parentID == layer.id else { throw Problem.target }
            return child.name
        }
        let track = layer.anim.switchIndex
        let clock = p.frameClock
        let original = span.map { Int(track.value(at: clock.seconds($0))) }
        let result = try choose(original,names)
        let changed = original.indices.reduce(0) { $0 + (original[$1] == result[$1] ? 0 : 1) }
        return Preview(layerIndex: i, original: original, proposed: result, changed: changed)
    }

    /// Returns the number of project frame samples actually changed. Keep the
    /// old boundary key (including ID/label) when present. No setKey tolerance:
    /// at high fps it could silently merge two adjacent phonemes into one.
    @discardableResult
    static func apply(_ c: Command, in p: inout Project) throws -> Int {
        install(try preview(c,in:p),startFrame:c.startFrame,in:&p)
    }

    /// Externally timed explicit drawing slots, with the same driven-channel
    /// and adjacent-key protection as retakes.
    static func applyTimedSlots(layerID: UUID, startFrame: Int, slots: [Int], in p: inout Project) throws -> Int {
        let plan = try preview(layerID:layerID,startFrame:startFrame,count:slots.count,in:p) { _,names in
            guard slots.allSatisfy(names.indices.contains) else { throw Problem.shape }
            return slots
        }
        return install(plan,startFrame:startFrame,in:&p)
    }

    static func applyTimedSlots(layerID: UUID, startFrame: Int, slots: [Int],
                                retain: Set<Int>, in p: inout Project) throws -> Int {
        let plan = try preview(layerID:layerID,startFrame:startFrame,count:slots.count,in:p) { _,names in
            guard slots.allSatisfy(names.indices.contains) else { throw Problem.shape }
            return slots
        }
        return install(plan,startFrame:startFrame,retain:retain,in:&p)
    }

    private static func install(_ plan: Preview,startFrame:Int,retain:Set<Int> = [],in p: inout Project) -> Int {
        guard plan.changed > 0 || !retain.isEmpty else { return 0 }
        let i = plan.layerIndex, track = p.layers[i].anim.switchIndex
        let span = startFrame..<(startFrame+plan.proposed.count)
        let clock = p.frameClock, result = plan.proposed
        let start = clock.seconds(span.lowerBound)
        let end = min(p.duration, clock.seconds(span.upperBound))
        var keys = Array(track.keys.prefix(while: { $0.time < start }))
        let prior = (keys.last?.value ?? track.defaultValue)
        var before = Int(prior)
        var cursor = keys.count
        for j in result.indices {
            let t = clock.seconds(span.lowerBound + j)
            while cursor < track.keys.count && track.keys[cursor].time < t { cursor += 1 }
            if cursor < track.keys.count && track.keys[cursor].time == t {
                var old = track.keys[cursor]
                old.value = Double(result[j])
                keys.append(old)
            } else if before != result[j] || retain.contains(span.lowerBound+j) {
                keys.append(Keyframe(time: t, value: Double(result[j]), easing: .linear))
            }
            before = result[j]
        }
        let after = track.keys.drop(while: { $0.time < end })
        let restore = track.value(at: end)
        if after.first?.time != end && Double(before) != restore {
            keys.append(Keyframe(time: end, value: restore, easing: .linear))
        }
        keys += after
        p.layers[i].anim.switchIndex.keys = keys
        return plan.changed
    }
}
