import Foundation

/// Pure, bounded, project-local preflight. Shared by native exchange review
/// and the chat inspection. No URL, attachment, script, upload or device API.
/// A zero count is not a certificate of third-party compatibility.
enum MohoPreflight {
    /// Count actual pictures, including a final partial picture at 1001 rates.
    /// Individual action, sample, byte and work budgets are still enforced.
    static let exchangeSeconds = 600
    static func exchangeFrames(_ project:Project) -> Int? {
        let clock = project.frameClock
        guard let count = clock.count(seconds:project.duration),
              let maximum = clock.count(seconds:Double(exchangeSeconds)),
              count <= maximum else { return nil }
        return count
    }
    // A project starts at picture 1. An ordinary action starts at local
    // time zero on picture 1 and adds an editable terminal boundary at N+1.
    // Picture 0 is the Moho setup value, not part of either duration.
    static let actionChannelSampleLimit = 16_384
    static let documentSampleBudget = 65_000
    static let documentWorkBudget = 8_000_000
    static let documentReadKeyBudget = 80_000

    struct VisibilityPlan {
        let frames:[Int]
        let values:[Bool]
    }

    /// New copies may preserve the effective exposure as a native held Bool
    /// channel. Setup frame zero and the saved eye remain independent.
    /// A non-frame-aligned in-point or gate cannot be represented exactly:
    /// do not silently round it or turn it into animated alpha.
    static func visibilityPlan(_ block:TimelineBlock,clock:FrameClock,pictures:Int) -> VisibilityPlan? {
        guard pictures > 0,block.valid else { return nil }
        func address(_ time:Double) -> Int? {
            let n = time*clock.rate
            guard n.isFinite,let f = Int(exactly:n.rounded()),f >= 0,f < pictures,
                  clock.seconds(f) == time else { return nil }
            return f
        }
        guard let start = address(block.start) else { return nil }
        var changes = Set([0,start])
        for gate in block.gates {
            guard let f = address(gate.time) else { return nil }
            changes.insert(f)
        }
        let initial = block.shown(at:0)
        var frames = [0], values = [initial]
        for f in changes.sorted() where f > 0 {
            let shown = block.shown(at:clock.seconds(f))
            if shown != values.last {
                frames.append(f+1); values.append(shown)
            }
        }
        guard frames.count <= actionChannelSampleLimit else { return nil }
        return VisibilityPlan(frames:frames,values:values)
    }

    static func supportsVisibility(_ layer:Layer,in p:Project) -> Bool {
        // Only ordinary emitted layers. Other construction/driver losses
        // are reported separately; no claim about the composited picture.
        guard let block = layer.timelineBlock,layer.stageLane == nil,layer.jointPatch == nil,
              let pictures = exchangeFrames(p) else { return false }
        guard emittedForVisibility(layer,in:p) else { return false }
        return visibilityPlan(block,clock:p.frameClock,pictures:pictures) != nil
    }

    /// Ordinary keyed visibility and signed gates have independent clocks
    /// in Animuse. Never overwrite one with the other in the exchange copy.
    static func supportsSmartVisibility(_ layer:Layer,in p:Project) -> Bool {
        layer.kind == .vector && layer.timelineBlock == nil && layer.stageLane == nil &&
        layer.smartChannels?.contains(where:{ $0.property == .layerVisibility }) == true &&
        SmartProperty.layerVisibility.accepts(0,layer:layer) && emittedForVisibility(layer,in:p)
    }

    private static func emittedForVisibility(_ layer:Layer,in p:Project) -> Bool {
        let emitted = layer.isContainer || (layer.kind == .vector &&
            (layer.art?.isEmpty == false || p.layer(layer.parentID)?.kind == .switchLayer))
        guard emitted else { return false }
        // A child of an omitted or broken hierarchy is not independently
        // emitted by the clean-copy writer, even if its own kind is vector.
        var parent = layer.parentID,seen:Set<UUID> = [layer.id],depth = 0
        while let id = parent {
            guard depth < 31,seen.insert(id).inserted,
                  let ancestor = p.layer(id),ancestor.isContainer else { return false }
            parent = ancestor.parentID; depth += 1
        }
        return true
    }

    enum GateProblem: String, LocalizedError, CaseIterable {
        case precision = "smartVisibilityPrecision"
        case frames = "smartVisibilityFrames"
        case readback = "smartVisibilityReadback"
        var scope: String {
            switch self {
            case .precision: return "智能骨显隐切点在弧度转换后重合或超出可还原精度，请拉开相邻角度"
            case .frames: return "保留智能骨显隐切点后，同一驱动单向动作超过 256 档，请拆分驱动"
            case .readback: return "交换副本未能还原智能骨显隐驱动或切点，请保留 Animuse 原稿"
            }
        }
        var errorDescription: String? { scope + "。未生成 .moho 副本。" }
    }

    /// In-range near-180° keys can be genuine cuts, not rounded multiples
    /// of pi. Tolerate six-decimal radians only for an overshooting edge.
    static func dialDegrees(_ radians: Double, setup: Double) -> Double {
        let angle = -(radians - setup) * Angle.rad2deg
        let magnitude = abs(angle)
        if magnitude > 180 && magnitude - 180 < 0.0001 { return angle < 0 ? -180 : 180 }
        if magnitude < 0.01 && 0.01 - magnitude <= 1e-12 { return angle < 0 ? -0.01 : 0.01 }
        return angle
    }

    struct DialKeys {
        var continuous = Set<Double>()
        var gates = [[SmartChannelStop]]()

        /// Coalesce radian round-off on continuous channels as before. The
        /// Bool tracks are separate: each distinct cut reserves its own
        /// driver frame, shared only by stops at exactly the same angle.
        func clock(positive: Bool, restAngle: Double) throws -> (angles: [Double], continuous: [Double]) {
            var scalar = [Double]()
            for a in continuous.filter({ ($0 > 0) == positive }).sorted(by: { abs($0) < abs($1) }) {
                if let last = scalar.last, abs(last - a) <= 1e-7 { continue }
                scalar.append(a)
            }
            let held = Set(gates.flatMap { $0 }.map(\.angle).filter { ($0 > 0) == positive })
            guard !held.isEmpty else { return (scalar, scalar) }
            let angles = held.union(scalar).sorted { abs($0) < abs($1) }
            guard angles.count <= 256 else { throw GateProblem.frames }
            // The driver must still be strictly monotone after conversion.
            // Distinct angles can collapse when added to a nonzero rest angle.
            let setup = -restAngle * Angle.deg2rad
            func decoded(_ angle: Double) -> Double {
                MohoPreflight.dialDegrees(-(restAngle + angle) * Angle.deg2rad, setup: setup)
            }
            var previous = 0.0
            for angle in angles {
                let read = decoded(angle)
                guard (positive ? read > previous : read < previous),
                      (0.01...180).contains(abs(read)), abs(read - angle) <= 1e-12 else {
                    throw GateProblem.precision
                }
                previous = read
            }
            // The native minimum spacing applies within a single target
            // only. Different layers can have arbitrarily close held cuts.
            for gate in gates {
                let stops = gate.filter { ($0.angle > 0) == positive }.map {
                    SmartChannelStop.displayGate(angle: decoded($0.angle), shown: $0.delta == 1)
                }
                if !stops.isEmpty, (try? stops.validateDial()) == nil { throw GateProblem.precision }
            }
            return (angles, scalar)
        }
    }

    /// One collection path for native export and the Agent's local preflight.
    static func dialKeys(_ p: Project, notes: inout Set<String>) -> [UUID: DialKeys] {
        var keys = [UUID: DialKeys]()
        func collect(_ list: [SmartChannelTrack]?, layer:Layer? = nil) {
            for track in list ?? [] {
                if track.property == .layerVisibility {
                    guard let layer, MohoPreflight.supportsSmartVisibility(layer,in:p) else {
                        notes.insert("非矢量层、专用层或已有时间块的智能骨显隐开关未写入；不替换原显隐键或透明度。")
                        continue
                    }
                    keys[track.driver, default: DialKeys()].gates.append(track.stops)
                    continue
                }
                guard track.property != .boneScaleY && track.property != .layerSwitch else {
                    notes.insert("智能骨骼的纵向骨骼缩放、切换属性暂不写入动作。")
                    continue
                }
                keys[track.driver, default: DialKeys()].continuous.formUnion(track.stops.map(\.angle))
                if track.stops.contains(where: { $0.easing != .linear }) { notes.insert("智能骨骼分档按线性角度键转换。") }
            }
        }
        for bone in p.bones { collect(bone.smartChannels) }
        for layer in p.layers {
            collect(layer.smartChannels,layer:layer)
            for track in layer.smartShapes ?? [] {
                keys[track.driver, default: DialKeys()].continuous.formUnion(track.stops.map(\.angle))
                if track.stops.contains(where: { $0.strength != 1 || $0.easing != .linear }) {
                    notes.insert("点动作已将强度计入位置，分档之间按线性角度键转换。")
                }
            }
        }
        return keys
    }

    static func maximumActionLastFrame(_ clock: FrameClock) -> Int {
        (clock.count(seconds: Double(exchangeSeconds)) ?? 0) + 1
    }

    static func actionLastFrame(seconds: Double, clock: FrameClock) -> Int? {
        guard let intervals = clock.count(seconds: seconds),
              intervals < maximumActionLastFrame(clock) else { return nil }
        return intervals + 1
    }

    enum ActionProblem: LocalizedError, CaseIterable, Hashable {
        case duration, keys, channelSamples, documentSamples, documentWork, documentReadKeys
        var code: String {
            switch self {
            case .duration: return "actionDuration"
            case .keys: return "actionKeys"
            case .channelSamples: return "actionChannelSamples"
            case .documentSamples: return "actionDocumentSamples"
            case .documentWork: return "actionDocumentWork"
            case .documentReadKeys: return "actionDocumentReadKeys"
            }
        }
        var scope: String {
            switch self {
            case .duration: return "普通动作时长无效或超过 \(exchangeSeconds) 秒的完整画格范围（与主时间线分开）"
            case .keys: return "普通动作含无效或超出本动作时长的关键帧"
            case .channelSamples: return "普通动作单轨转换超过 \(actionChannelSampleLimit) 个可交换采样（含设置帧）"
            case .documentSamples: return "普通动作转换超出工程可用采样预算"
            case .documentWork: return "普通动作转换超出工程可用计算预算"
            case .documentReadKeys: return "普通动作展开为可编辑标量键后超出工程可用键预算（总计最多 \(documentReadKeyBudget)）"
            }
        }
        var errorDescription: String? {
            scope + "。请缩短或拆分动作、减少关键帧，或保留 Animuse 工程；未生成 .moho 副本。"
        }
    }

    /// Moho stores keys on whole pictures; picture f starts at (f-1)/rate.
    /// A key between two pictures cannot keep its own time. A linear bend is
    /// sampled at both neighbours so it keeps its slope on either side. A
    /// held track changes at the first picture it applies to: keep that
    /// picture and the one before, so rounding never moves a cut. Neighbours
    /// past `last` are clipped; frame zero stays the setup value.
    static func keyPictures(_ time: Double, clock: FrameClock, last: Int, held: Bool,
                            into frames: inout Set<Int>) {
        // Compare actual timestamps. Snapping with an epsilon can move a
        // held cut that is one representable timestamp after a frame.
        guard time <= clock.seconds(last-1) else { frames.insert(last); return }
        var slot = Int((time * clock.rate).rounded(.down))
        if clock.seconds(slot) < time { slot += 1 }
        if slot > 0 && clock.seconds(slot-1) >= time { slot -= 1 }
        if slot > 0 && (held || clock.seconds(slot) != time) { frames.insert(slot) }
        frames.insert(slot + 1)
    }

    struct ActionScalarPlan {
        let frames: [Int]
        let samplesEveryFrame: Bool
        let work: Int
        let readKeys: Int
    }

    static func actionScalarPlan(_ tracks: [Track], duration: Double, clock: FrameClock) throws -> ActionScalarPlan? {
        let live = tracks.filter { !$0.isEmpty && !$0.isMuted }
        guard !live.isEmpty else { return nil }
        guard let last = actionLastFrame(seconds: duration, clock: clock) else { throw ActionProblem.duration }
        var frames: Set<Int> = [1, last]
        var dense = false, keyCount = 0
        for track in live {
            guard track.keys.count <= actionChannelSampleLimit else { throw ActionProblem.channelSamples }
            keyCount += track.keys.count
            dense = dense || track.modifier != nil
            var previous = -1.0
            for k in track.keys {
                guard k.time.isFinite, k.time >= 0, k.time > previous, k.time <= duration + 1e-6,
                      k.value.isFinite else { throw ActionProblem.keys }
                dense = dense || k.easing != .linear || k.motion != nil
                keyPictures(k.time, clock: clock, last: last, held: track.isDiscrete, into: &frames)
                previous = k.time
            }
        }
        // Account for frame zero before allocating the dense sequence.
        let count = dense ? last : frames.count
        guard count < actionChannelSampleLimit else { throw ActionProblem.channelSamples }
        let work = count * keyCount
        guard work <= documentWorkBudget else { throw ActionProblem.documentWork }
        // A Vec2/Vec3 channel shares frames in the file but expands to
        // both component tracks. The reader budgets setup plus frame 1.
        return ActionScalarPlan(frames: dense ? Array(1...last) : frames.sorted(),
                                samplesEveryFrame: dense, work: work, readKeys: (count+2)*tracks.count)
    }

    struct ActionSwitchPlan {
        let frames: [Int]
        let choices: [Int]
        let sampled: Bool
    }

    static func actionSwitchPlan(_ track: Track, duration: Double, clock: FrameClock,
                                 childCount: Int) throws -> ActionSwitchPlan? {
        guard !track.isEmpty, !track.isMuted else { return nil }
        guard let last = actionLastFrame(seconds: duration, clock: clock) else { throw ActionProblem.duration }
        guard track.isDiscrete, track.modifier == nil else { throw ActionProblem.keys }
        guard track.keys.count <= actionChannelSampleLimit else { throw ActionProblem.channelSamples }
        func choice(_ value: Double) throws -> Int {
            guard let i = Int(exactly: value), (0..<childCount).contains(i) else { throw ActionProblem.keys }
            return i
        }
        let setup = try choice(track.defaultValue)
        var frames = [0, 1], choices = [setup, setup]
        var previous = -1.0, sampled = false
        for k in track.keys {
            guard k.time.isFinite, k.time >= 0, k.time > previous, k.time <= duration + 1e-6 else {
                throw ActionProblem.keys
            }
            previous = k.time
            // A switch cannot appear before its key. Check the physical
            // timestamp again at fractional rates instead of rounding down.
            var slot = Int((k.time * clock.rate).rounded(.down))
            if clock.seconds(slot) < k.time { slot += 1 }
            if slot > 0 && clock.seconds(slot-1) >= k.time { slot -= 1 }
            let frame = min(last, slot+1)
            sampled = sampled || clock.seconds(frame-1) != k.time
            let next = try choice(k.value)
            if frames.last == frame { choices[choices.count-1] = next }
            else { frames.append(frame); choices.append(next) }
        }
        // The last held choice supplies the terminal frame even if the
        // final key happens much earlier, retaining the reusable duration.
        if frames.last != last { frames.append(last); choices.append(choices.last ?? setup) }
        guard frames.count <= actionChannelSampleLimit else { throw ActionProblem.channelSamples }
        return ActionSwitchPlan(frames: frames, choices: choices, sampled: sampled)
    }

    /// Use the same authored-channel plan as the actual writer. Shared
    /// main-line/Smart Bone budgets can still reduce the remaining budget
    /// during export; this local summary only claims definite action limits.
    private static func ordinaryActionFindings(_ p: Project) -> [Finding] {
        guard !p.actionList.isEmpty, p.actionList.count <= 256, p.layers.count <= 1024,
              p.bones.count <= 512 else { return [] }
        let byParent = Dictionary(grouping: p.layers, by: \.parentID)
        var writable = Set<UUID>(), switchCounts = [UUID: Int]()
        func visit(_ parent: UUID?, switchParent: Bool = false, depth: Int = 0) {
            guard depth < 32 else { return }
            for layer in byParent[parent] ?? [] {
                guard layer.isContainer || switchParent || (layer.kind == .vector && layer.art?.isEmpty == false),
                      writable.insert(layer.id).inserted else { continue }
                if layer.kind == .switchLayer { switchCounts[layer.id] = byParent[layer.id]?.count ?? 0 }
                if layer.isContainer { visit(layer.id, switchParent: layer.kind == .switchLayer, depth: depth+1) }
            }
        }
        visit(nil)
        let bones = Set(p.bones.map(\.id))
        var affected = [ActionProblem: Int](), samples = 0, work = 0, readKeys = 0
        for clip in p.actionList {
            // The writer rejects invalid length even for channels that
            // cannot be carried over to a clean exchange document.
            var issues = Set<ActionProblem>()
            do {
                guard actionLastFrame(seconds: clip.duration, clock: p.frameClock) != nil else { throw ActionProblem.duration }
                func inspect(_ channels: [[Track]]) {
                    for tracks in channels {
                        guard samples <= documentSampleBudget, work <= documentWorkBudget else { return }
                        do {
                            if let plan = try actionScalarPlan(tracks, duration: clip.duration, clock: p.frameClock) {
                                samples += plan.frames.count+1
                                work += plan.work; readKeys += plan.readKeys
                            }
                        } catch let problem as ActionProblem { issues.insert(problem) }
                        catch { issues.insert(.keys) }
                    }
                }
                for (id, a) in clip.bones where bones.contains(id) { inspect([[a.x,a.y],[a.rotation],[a.scaleX]]) }
                for (id, a) in clip.layers where writable.contains(id) {
                    inspect([[a.x,a.y],[a.scaleX,a.scaleY],[a.rotation],[a.opacity]])
                    guard samples <= documentSampleBudget else { break }
                    if !a.switchIndex.isEmpty && !a.switchIndex.isMuted {
                        do {
                            guard let count = switchCounts[id] else { throw ActionProblem.keys }
                            if let plan = try actionSwitchPlan(a.switchIndex, duration: clip.duration,
                                                               clock: p.frameClock, childCount: count) {
                                samples += plan.frames.count
                                readKeys += plan.frames.count-1 // switch setup is not an editable key
                            }
                        } catch let problem as ActionProblem { issues.insert(problem) }
                        catch { issues.insert(.keys) }
                    }
                }
            } catch let problem as ActionProblem { issues.insert(problem) }
            catch { issues.insert(.keys) }
            for issue in issues { affected[issue, default: 0] += 1 }
        }
        // Whole-document limits are one finding, not a count of bad clips.
        if samples > documentSampleBudget { affected[.documentSamples] = 1 }
        if work > documentWorkBudget { affected[.documentWork] = 1 }
        if readKeys > documentReadKeyBudget { affected[.documentReadKeys] = 1 }
        return ActionProblem.allCases.compactMap { issue in
            affected[issue].map { Finding(code: issue.code, scope: issue.scope, level: .limit, count: $0) }
        }
    }
    static func checkOrdinaryActionLimits(_ p: Project) throws {
        let codes = Set(ordinaryActionFindings(p).map(\.code))
        if let problem = ActionProblem.allCases.first(where: { codes.contains($0.code) }) { throw problem }
    }

    enum Level: String, Codable { case omitted, approximation, limit }
    struct Finding: Codable, Hashable {
        let code: String
        let scope: String
        let level: Level
        let count: Int
    }

    /// Counts in a saved project are historical observations, not a trusted
    /// description of a file on disk. Only the clean writer provides 'output',
    /// measured after reopening the new bytes, not estimated from local layers.
    struct SourceReview: Codable, Hashable {
        let recorded: MohoSourceCounts?
        let output: MohoSourceCounts?

        var findings: [Finding] {
            guard let s = recorded else {
                return [.init(code: "source.unknown", scope: "没有导入时的原件清单", level: .limit, count: 1)]
            }
            var list: [Finding] = []
            func lost(_ code: String, _ detail: String, _ count: Int) {
                if count > 0 { list.append(.init(code: "source." + code, scope: detail, level: .omitted, count: count)) }
            }
            // A clean export may recreate a palette from live painted shapes.
            // A count deficit is measurable, not the identities of lost styles.
            if let original = s.styles, original > 0 {
                if let rebuilt = output?.styles, rebuilt < original {
                    lost("styles", "顶层样式条目净减少", original - rebuilt)
                } else {
                    list.append(.init(code: "source.styleIdentity", scope: "原件样式关联未核实",
                                      level: .approximation, count: original))
                }
            }
            lost("particles", "原件粒子层", s.particles)
            lost("nestedMeshes", "未读取子树中的网格层", s.skippedMeshes)
            lost("unsupported", "原件其他不支持的图层类型", s.other)
            if s.incomplete || s.styles == nil || output?.incomplete == true {
                list.append(.init(code: "source.partial", scope: "原始结构计数不完整", level: .limit, count: 1))
            }
            return list
        }

        static func counts(_ item: MohoSourceCounts) -> String {
            let styles = item.styles.map { String($0) } ?? "未知"
            let prefix = item.incomplete ? "仅已识别部分：" : ""
            return "\(prefix)顶层样式 \(styles)、粒子层 \(item.particles)、网格层 \(item.meshes)"
        }

        var summary: String {
            var lines: [String] = []
            if let s = recorded {
                lines.append("导入记录（全工程）：\(Self.counts(s))。")
            } else {
                lines.append("仅有原件指纹，未记录原始结构；无法判断导入时已损失的内容。")
            }
            if let output { lines.append("重建副本回读：\(Self.counts(output))。") }
            if let s = recorded {
                let omitted = findings.filter { $0.level == .omitted }
                if !omitted.isEmpty {
                    lines.append("普通重建损失：" + omitted.map { "\($0.scope) ×\($0.count)" }.joined(separator: "；") + "。")
                }
                if (s.styles ?? 0) > 0 { lines.append("普通重建按画稿重建样式，颜色可见不代表原样式关联仍可编辑。") }
            }
            lines.append("计数不证明内容一致或完整兼容。需要保留原件结构时，请另选同一原件预览保留式回写。")
            return lines.joined()
        }
    }

    static func sourceReview(_ p: Project, output: MohoSourceCounts? = nil) -> SourceReview? {
        guard p.mohoOrigin != nil else { return nil }
        return SourceReview(recorded: p.mohoSourceCounts, output: output)
    }

    struct Receipt: Codable, Hashable {
        let findings: [Finding]
        let counts: [String:Int]
        let verifiedInDesktopMoho: Bool
        var sourceReview: SourceReview?

        /// The UI binds consent to this preview, never to a previous file,
        /// a model response or an earlier set of privacy options.
        func allowsSave(preview: UUID, reviewed: UUID?) -> Bool {
            sourceReview == nil || reviewed == preview
        }

        var summary: String {
            let message = findings.filter { !$0.code.hasPrefix("source.") }.map { f in
                let prefix = f.level == .limit ? "限制" : (f.level == .omitted ? "不保留" : "近似")
                return "\(prefix)：\(f.scope) ×\(f.count)"
            }
            let list = message.isEmpty ? "当前工程内未检出其他已知高风险项" : message.joined(separator: "；")
            return "Moho 交换预检 · " + (sourceReview?.summary ?? "") + "\(counts["layers"] ?? 0) 层，\(counts["shapes"] ?? 0) 形状，\(counts["bones"] ?? 0) 骨骼。\(list)。仅核对当前工程，不读外部文件，不代表桌面 Moho 已通过。"
        }
    }

    struct FullTurnError: LocalizedError {
        var errorDescription: String? {
            "当前交换器仅写双向智能骨，不能保留整圈循环。未生成 .moho 或回写副本；请保留 Animuse 工程或交付成片。"
        }
    }
    static func checkFullTurns(_ p: Project) throws {
        guard !p.layers.contains(where: { $0.smartChannels?.contains(where: { $0.fullTurn }) == true })
        else { throw FullTurnError() }
    }

    enum LiveBucketError: LocalizedError {
        case unsupported, pointColors
        var errorDescription: String? {
            switch self {
            case .unsupported:
                return "联动填色不能写入 .moho 或回写原件。请保留 Animuse 工程，或将当前画面导出为 SVG；无逐点键时可先固定填色，再新建交换副本。"
            case .pointColors:
                return "点色填充尚不能无损交换成 .moho，未生成文件。请保留 Animuse 原稿，或输出普通 SVG、PNG、视频。"
            }
        }
    }
    static func checkLiveBuckets(_ p: Project) throws {
        if p.layers.contains(where:{ $0.art?.hasPointColors == true }) { throw LiveBucketError.pointColors }
        if p.layers.contains(where: { $0.art?.hasBucketRegions == true }) {
            throw LiveBucketError.unsupported
        }
    }

    static func summary(_ project: Project) -> String { inspect(project).summary }

    /// Never disclose a digest, filename, tag, URL or file permission to a model.
    static func overlaySummary(_ p: Project, layerID: UUID? = nil) -> String {
        let head = "Moho 原件回写预检 · 未读取原件，未保存文件。"
        do { try checkFullTurns(p); try checkLiveBuckets(p) } catch { return head + error.localizedDescription }
        guard p.mohoOrigin != nil else {
            return head + "缺少原件指纹。请从原件新建工程，编辑后重新选择同一原件。"
        }
        if let layerID, p.layer(layerID) == nil { return head + "所选图层不存在。" }
        let scope = p.layers.filter { layerID == nil || $0.id == layerID }
        let keyed = scope.filter { !$0.anim.isEmpty }.count
        let switches = scope.filter { $0.kind == .switchLayer }.count
        let paths = scope.filter { $0.pathFollow != nil }.count
        let history = sourceReview(p)?.summary ?? ""
        return head + history + "已记录原件指纹。范围：\(scope.count) 层（含键 \(keyed)，切换 \(switches)，跟随路径 \(paths)）。"
            + "可核对纯色或透明底色、图层变换、显隐、切换曝光、跟随进度、本地静态描边、骨骼主轨、原骨架内逐点绑定和柔性骨组。共享锚点须一致。这里只统计候选，不判断是否已修改。"
            + "可先说「调整层序 层名 上移」或「延长片长 264帧」（新总帧数）。仅限同级普通矢量调序、原帧率（整数或 23.976 / 29.97 / 59.94）延长至 \(exchangeSeconds) 秒内；回写时另查源文件依赖。"
            + "要编辑矢量节点，可说「第24帧 矢量点 导线 0:1 入柄 偏移 0,26」（帧、形状、命令均从 0 开始）。保留首帧和原拓扑，回写只支持可表达的原生锚点与切线。"
            + "请打开 Moho 工程交换，重选同一原件并核对整份差异。保留原文件中的隐藏数据，不支持的改动会中止；只能另存副本。"
    }

    /// Count authored rebound keys, not rendered samples. Keep the notice
    /// even when a host channel is omitted or an action is not placed.
    private static func reboundKeys(_ p:Project) -> Int {
        var count = 0
        func scan(_ track:Track) {
            for key in track.keys where key.motion?.isRebound == true { count += 1 }
        }
        func layer(_ a:LayerAnimation) {
            scan(a.x); scan(a.y); scan(a.rotation); scan(a.scaleX); scan(a.scaleY); scan(a.opacity)
        }
        func bone(_ a:BoneAnimation) {
            scan(a.x); scan(a.y); scan(a.rotation); scan(a.scaleX); scan(a.scaleY)
        }
        for l in p.layers { layer(l.anim) }
        for b in p.bones { bone(b.anim) }
        scan(p.camera.x); scan(p.camera.y); scan(p.camera.zoom)
        if let lens = p.camera.multiplane {
            scan(lens.focus)
            if let camera = lens.camera3D {
                for c in Camera3D.Channel.allCases { scan(camera.track(c)) }
            }
        }
        for action in p.actionList {
            for a in action.layers.values { layer(a) }
            for a in action.bones.values { bone(a) }
        }
        return count
    }

    static func inspect(_ p: Project, includeProduction: Bool = false, output: MohoSourceCounts? = nil) -> Receipt {
        var findings: [Finding] = [], counts: [String:Int] = [:]
        func issue(_ level: Level, _ code: String, _ scope: String, _ number: Int) {
            if number > 0 { findings.append(.init(code: code, scope: scope, level: level, count: number)) }
        }
        counts["layers"] = p.layers.count
        counts["bones"] = p.bones.count
        counts["actions"] = p.actionList.count
        counts["links"] = p.linkedSceneList.count
        func layers(_ test: (Layer) -> Bool) -> Int {
            p.layers.reduce(0) { $0 + (test($1) ? 1 : 0) }
        }
        func bones(_ test: (Bone) -> Bool) -> Int {
            p.bones.reduce(0) { $0 + (test($1) ? 1 : 0) }
        }
        issue(.limit,"liveBucket","联动填色需固定后再新建交换副本，不支持原件回写",layers { $0.art?.hasBucketRegions == true })
        if p.canvasWidth > 8192 || p.canvasHeight > 8192 || p.fps > 120 ||
            exchangeFrames(p) == nil || p.layers.count > 1024 || p.bones.count > 512 ||
            p.actionList.count > 256 || p.markersList.count > 4095 {
            issue(.limit,"documentLimits","工程尺寸、时长、帧率或数量超限",1)
        }
        findings += ordinaryActionFindings(p)
        var shapeCount = 0, curves = 0, gradient = 0, inkNoise = 0, pointTint = 0, directional = 0
        var paint = 0, hidden = 0, pressure = 0, dynamic = 0, liquid = 0, reveal = 0
        for layer in p.layers where layer.kind == .vector {
            for shape in layer.art?.shapes ?? [] {
                shapeCount += 1
                if shape.commands.contains(where: { command in
                    switch command { case .cubic, .quad: return true; default: return false }
                }) { curves += 1 }
                if shape.liquidMode != .normal { liquid += 1 }
                if shape.gradient != nil {
                    if isSolidPaint(shape) { paint += 1 } else { gradient += 1 }
                }
                if let ink = shape.ink {
                    hidden += ink.hiddenEdges.count
                    if !ink.stops.isEmpty { pressure += 1 }
                    if ink.stops.contains(where: { $0.hex.uppercased() != (shape.strokeHex ?? "").uppercased() }) { pointTint += 1 }
                    if !ink.keys.isEmpty { reveal += 1 }
                    if ink.keys.contains(where: { $0.route != .serial }) { directional += 1 }
                    if ink.hasNoise || ink.hasBrushKeys || ink.redrawEvery != nil { inkNoise += 1 }
                }
            }
            if layer.hasPointKeys { dynamic += 1 }
        }
        counts["shapes"] = shapeCount
        counts["pointRigLayers"] = layers { $0.hasPointRig }
        counts["flexiLayers"] = layers {
            $0.kind == .vector && $0.bindingMode == .smooth && !$0.boundBoneIDs.isEmpty &&
                ($0.flexibleBoneCount ?? $0.boundBoneIDs.count) > 0
        }
        issue(.approximation,"pointRig","逐点绑定的曲线手柄（退化轮廓细分时丢失绑定）",counts["pointRigLayers"] ?? 0)
        issue(.approximation,"flexi","柔性骨骼权重（保留骨骼范围）",counts["flexiLayers"] ?? 0)
        issue(.omitted,"voiceCues","待配音台词",p.voiceCues?.count ?? 0)
        issue(.omitted,"signalDials","麦克风或手柄控制", (p.microphoneDial == nil ? 0 : 1) + (p.controllerDial == nil ? 0 : 1))
        counts["pointAnimationLayers"] = dynamic
        counts["uniformPaintTracks"] = paint
        issue(.omitted,"sharedStyles","本地样式库与分属性关联（只保留可交换的外观值）",p.sharedStyles.count)
        counts["hiddenEdges"] = hidden
        issue(.omitted,"editorPoints","点工具隐藏标记和多分支联动关系（几何仍可交换）",layers {
            $0.art?.shapes.contains(where:{ $0.hiddenAnchors != nil || $0.pointJunctions != nil }) == true
        })
        issue(.limit,"pointColors","逐点混色填充不支持写入 Moho；保留 Animuse 工程或交付画面",layers { $0.art?.hasPointColors == true })
        counts["pressureShapes"] = pressure
        counts["pathFollowers"] = layers { $0.pathFollow != nil }
        if shapeCount == 0 && p.bones.isEmpty {
            issue(.limit, "empty", "缺少可交换矢量形状或骨骼", 1)
        }
        if !includeProduction {
            issue(.omitted,"production","制作标签与注释（默认私密）",layers { $0.production?.tags.isEmpty == false || $0.production?.note.isEmpty == false })
        }
        issue(.omitted,"labels","图层标签色",layers { $0.production?.color != nil })
        counts["visibilityLayers"] = layers { supportsVisibility($0,in:p) }
        counts["smartVisibilityLayers"] = layers { supportsSmartVisibility($0,in:p) }
        if (counts["smartVisibilityLayers"] ?? 0) > 0, p.layers.count <= 1024, p.bones.count <= 512 {
            var notes = Set<String>(), affected = [GateProblem:Int]()
            let keys = dialKeys(p, notes: &notes)
            for bone in p.bones {
                guard let dial = keys[bone.id], !dial.gates.isEmpty else { continue }
                for positive in [false, true] {
                    do { _ = try dial.clock(positive: positive, restAngle: bone.restAngle) }
                    catch let error as GateProblem { affected[error, default: 0] += 1 }
                    catch { affected[.precision, default: 0] += 1 }
                }
            }
            for error in GateProblem.allCases {
                issue(.limit, error.rawValue, error.scope, affected[error] ?? 0)
            }
        }
        issue(.limit,"smartFullTurn","整圈智能骨所在图层（拒绝生成 .moho 或回写副本）",layers {
            $0.smartChannels?.contains(where: { $0.fullTurn }) == true
        })
        issue(.omitted,"smartVisibility","非矢量层、专用层或已有时间块的智能骨显隐开关",layers {
            $0.smartChannels?.contains(where:{ $0.property == .layerVisibility }) == true && !supportsSmartVisibility($0,in:p)
        })
        issue(.omitted,"visibility","非整帧或超出交换范围的显隐、入点及不支持层的时间块",layers {
            $0.timelineBlock != nil && !supportsVisibility($0,in:p)
        })
        issue(.omitted,"media","图像、文字、粒子等非矢量画面", layers { !$0.isContainer && $0.kind != .vector })
        issue(.omitted,"sound","声音及混音", p.audio != nil || p.audioArrangement != nil ? 1 : 0)
        issue(.omitted,"isolation","隔离组的独立合成",layers { $0.isolatedGroup == true })
        issue(.omitted,"matte","蒙版、混合或图层效果", layers { !$0.maskStencils.isEmpty || ($0.blendMode ?? .normal) != .normal || $0.effects?.isActive == true })
        issue(.omitted,"gradient","非纯色渐变",gradient + (p.backgroundGradient != nil ? 1 : 0))
        issue(.omitted,"boolean","液态运算",liquid)
        issue(.omitted,"shapeOrder","形状排序动画",layers { $0.art?.hasStackKeys == true })
        issue(.omitted,"brush","线条噪声、手绘强度键与重绘节拍",inkNoise)
        issue(.omitted,"inkFlow","显露方向与分笔错峰",directional)
        issue(.omitted,"inkColor","局部线色",pointTint)
        issue(.approximation,"reveal","线条显露与粗细",reveal)
        issue(.omitted,"binding","变形笼、弯曲器、关节补片或绑定偏移",layers {
            $0.warpCage != nil || $0.curvers?.isEmpty == false || $0.jointPatch != nil || $0.hasPoseOffsets
        })
        issue(.omitted,"boneSquashStretch","骨骼自动挤压拉伸的宽度补偿",bones { $0.squashStretch != nil })
        issue(.omitted,"rig","IK、动力学、换父或延迟约束",bones {
            $0.ikTargetID != nil || $0.ikChain != nil || $0.fkFollow != nil || $0.dynamics != nil || $0.parentCuts?.isEmpty == false
        })
        issue(.omitted,"reference","外部引用的活链接",p.linkedSceneList.count)
        issue(.omitted,"depth","多平面、摄影效果或跟拍", p.camera.multiplane != nil ||
                p.camera.exposure?.active == true || p.camera.subjectCues?.isEmpty == false ? 1 : 0)
        issue(.omitted,"special","专用层或三维源",layers { $0.meshStage != nil || $0.stageLane != nil })
        issue(.approximation,"customRebound","自定义弹跳和弹性键（仅可交换通道按帧采样，不保留回弹参数）",reboundKeys(p))
        issue(.approximation,"cycle","活引用烘焙",p.actionInstanceList.count)
        issue(.approximation,"path","沿径姿态、进度及偏移", counts["pathFollowers"] ?? 0)
        issue(.approximation,"skinning","平滑权重",layers { !$0.boundBoneIDs.isEmpty && $0.bindingMode == .smooth })
        issue(.approximation,"curves","贝塞尔控制柄",curves)
        issue(.approximation,"ink","逐点宽度",pressure)
        let source = sourceReview(p, output: output)
        findings += source?.findings ?? []
        return Receipt(findings: findings, counts: counts, verifiedInDesktopMoho: false, sourceReview: source)
    }

    /// Two or more identical stops are an editable RGBA color track.
    static func isSolidPaint(_ shape: VectorShape) -> Bool {
        func solid(_ g: Gradient) -> Bool {
            g.toHex == g.fromHex && (g.stops?.allSatisfy { $0.hex == g.fromHex } ?? true)
        }
        guard let g = shape.gradient, solid(g) else { return false }
        return shape.paintStyle?.keys.allSatisfy { solid($0.gradient) } ?? true
    }
}
