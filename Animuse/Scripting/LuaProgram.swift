import Foundation

/// The only source made available to a handoff is a local, immutable recipe.
/// Scripts edited or picked by a person never enter PlannerContext or a project.
enum LuaTemplate: String, CaseIterable, Identifiable {
    case bounce, shake, orbit
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bounce: return "图层弹跳"
        case .shake: return "骨骼摇摆"
        case .orbit: return "环绕运动"
        }
    }
    var source: String {
        let part = self == .shake ? "bones" : "layers"
        var check = self == .shake ? #"obj.writable and a.canKey(obj.id,"rotation")"# :
            #"obj.writable and obj.topLevel and a.canKey(obj.id,"y")"#
        if self == .orbit { check += #" and a.canKey(obj.id,"x")"# }
        let target = self == .shake ? "骨骼" : "顶层图层"
        let intro = """
        -- \(title)：选择第一条可写\(target)；可在 if 中加上 and obj.name == "指定名称"
        local a = animuse
        local id
        for _, obj in ipairs(a.\(part)) do
          if \(check) then id = obj.id; break end
        end
        assert(id)
        local start = a.frame
        local steps = math.min(math.floor(2*a.fps+0.5), a.last-start)
        assert(steps >= 2)

        """
        switch self {
        case .bounce:
            return intro + """
            local y = a.get(id, "y", start)
            for i = 0, steps do
              local t = i / steps
              local lift = 120 * math.abs(math.sin(3*math.pi*t)) * (1-t)
              a.key(id, "y", start+i, y-lift)
            end
            """
        case .shake:
            return intro + """
            local angle = a.get(id, "rotation", start)
            for i = 0, steps do
              local t = i / steps
              local wave = math.sin(4*math.pi*t) * (1-t)
              a.key(id, "rotation", start+i, angle+25*wave)
            end
            """
        case .orbit:
            return intro + """
            local x, y = a.get(id, "x", start), a.get(id, "y", start)
            for i = 0, steps do
              local angle = 2*math.pi*i / steps
              a.key(id, "x", start+i, x+80*(math.cos(angle)-1))
              a.key(id, "y", start+i, y+80*math.sin(angle))
            end
            """
        }
    }
}

enum LuaProgram {
    static let maximumBytes = 65_536
    static var engine: String { String(cString: aml_version()) }
    static var license: String { String(cString: aml_license()) }
    struct Problem: LocalizedError {
        let summary: String
        init(_ text: String) { summary = text }
        var errorDescription: String? { summary }
        static let invalid = Problem("脚本包含无效目标、值或指令，未应用。")
        static let size = Problem("仅支持 1–65,536 字节的 UTF-8 Lua 文本，不接受字节码。")
        static let stale = Problem("预演后工程或脚本已更改，请重新预演。")
    }
    struct Edit: Identifiable {
        let id: Int
        let target: String
        let detail: String
        let overwrites: Bool
    }
    struct Preview {
        fileprivate let base: Project
        fileprivate let candidate: Project
        fileprivate let source: String
        fileprivate let documentEpoch: UUID
        fileprivate let revision: Int
        let edits: [Edit]
        var changed: Bool { candidate != base }
        var replacements: Int { edits.filter(\.overwrites).count }
    }
    private enum Target {
        case bone(Bone)
        case layer(Layer)
        case camera

        var kind: Int32 {
            switch self {
            case .bone: return 1
            case .layer: return 2
            case .camera: return 3
            }
        }
        var name: String {
            switch self {
            case .bone(let b): return b.name
            case .layer(let l): return l.name
            case .camera: return "Camera"
            }
        }
        var topLevel: Bool {
            switch self {
            case .bone(let b): return b.parentID == nil
            case .layer(let l): return l.parentID == nil
            case .camera: return true
            }
        }
        var visible: Bool {
            if case .layer(let l) = self { return l.visible }
            return true
        }
        var description: String {
            switch self {
            case .bone: return "骨骼 · " + name
            case .layer: return "图层 · " + name
            case .camera: return "相机"
            }
        }
        var choices: Int32 {
            guard case .layer(let l) = self, l.kind == .switchLayer else { return 0 }
            return Int32(clamping: l.childIDs.count)
        }
        func flags(in project: Project) -> Int32 {
            switch self {
            case .bone: return 0
            case .layer(let l): return CelExposure.isTrack(l) ? 1 : 0
            case .camera:
                return (project.camera.multiplane?.enabled == true ? 1 : 0) | (project.isPerspectiveCamera ? 2 : 0)
            }
        }
        private static let names = ["x","y","rotation","scaleX","scaleY","opacity","zoom",
                                    "focus","yaw","pitch","roll","orbitYaw","orbitPitch","dolly","fov","switchIndex"]
        func row(_ channel: Int32) -> TimelineChannel? {
            guard Self.names.indices.contains(Int(channel)) else { return nil }
            let key = Self.names[Int(channel)]
            switch self {
            case .bone(let b): return BoneProperty(rawValue: key).map { .bone(b.id,$0) }
            case .layer(let l):
                if key == "switchIndex", choices>0 { return .switchLayer(l.id) }
                return LayerProperty(rawValue: key).map { .layer(l.id,$0) }
            case .camera: return CameraProperty(rawValue: key).map(TimelineChannel.camera)
            }
        }
    }

    /// A read-only snapshot of keyed scalar tracks. Keep all callbacks
    /// synchronous and bounded; no code may escape back into the UI.
    private final class Snapshot {
        let project: Project
        let targets: [Target]
        let externalBones: Set<UUID>
        let externalLayers: Set<UUID>
        let driven: Set<TimelineChannel>
        var trackCache: [TimelineChannel:Track] = [:]
        var readBudget = 1_000_000
        init(_ project: Project) throws {
            self.project = project
            guard project.bones.count + project.layers.count <= 1024,
                  (1...240).contains(project.fps), project.duration > 0,
                  project.duration.isFinite, project.duration <= 86_400 else {
                throw Problem("本工具支持至多 1,024 个对象、1–240 fps、24 小时以内的工程。")
            }
            try ProjectFile.validate(project)
            targets = project.bones.map(Target.bone) + project.layers.map(Target.layer) + [.camera]
            externalBones = Set(project.linkedSceneList.flatMap { $0.bones.values })
            externalLayers = Set(project.linkedSceneList.flatMap { [$0.groupID] + Array($0.layers.values) })
            var protected = Set<TimelineChannel>()
            for b in project.bones where b.ikTargetID != nil {
                if let chain=b.ikChain {
                    for joint in project.ikJoints(for:b,length:chain.count) {
                        protected.insert(.bone(joint.id,.rotation))
                    }
                }
                protected.insert(.bone(b.id,.rotation))
                if let parent = b.parentID { protected.insert(.bone(parent,.rotation)) }
            }
            for control in project.smartBoneList where control.enabled {
                for target in control.targets {
                    let id = target.targetID
                    switch target.kind {
                    case .boneRotation: protected.insert(.bone(id,.rotation))
                    case .layerX: protected.insert(.layer(id,.x))
                    case .layerY: protected.insert(.layer(id,.y))
                    case .layerOpacity: protected.insert(.layer(id,.opacity))
                    case .layerScale: protected.formUnion([.layer(id,.scaleX), .layer(id,.scaleY)])
                    case .layerSwitch: protected.insert(.switchLayer(id))
                    }
                }
            }
            let ids = Set(project.actionInstanceList.filter { !$0.muted && $0.weight > 0 }.map(\.clipID))
            for clip in project.actionList where ids.contains(clip.id) {
                for (id,anim) in clip.bones {
                    for key in BoneProperty.allCases where !anim[key].isEmpty { protected.insert(.bone(id,key)) }
                }
                for (id,anim) in clip.layers {
                    if !anim.switchIndex.isEmpty { protected.insert(.switchLayer(id)) }
                    for key in LayerProperty.allCases where !anim[key].isEmpty { protected.insert(.layer(id,key)) }
                }
            }
            driven = protected
        }

        func isEditable(_ target: Target) -> Bool {
            switch target {
            case .bone(let b): return !externalBones.contains(b.id)
            case .layer(let l):
                return !externalLayers.contains(l.id) && !l.tags.contains(where: { $0.hasPrefix("animuse:linked:") })
            case .camera: return true
            }
        }
        func sample(_ handle: Int32, _ channel: Int32, _ frame: Int32, _ query: Int32) -> Double {
            let index = Int(handle)-1
            let unsupported: Double = query == 2 ? 0 : .nan
            guard targets.indices.contains(index), let row = targets[index].row(channel) else { return unsupported }
            if trackCache[row] == nil { trackCache[row] = row.track(in: project) }
            guard let track = trackCache[row], track.modifier == nil,
                  track.keys.count <= 10_000 else { return unsupported }
            if query == 2 {
                return !track.isMuted && !driven.contains(row) && isEditable(targets[index]) ? 1 : 0
            }
            guard track.keys.count < readBudget else { return .nan }
            readBudget -= track.keys.count + 1
            let time = project.frameClock.seconds(Int(frame))
            if query == 1 { return track.key(at: time, tolerance: TimelineEditing.epsilon) == nil ? 0 : 1 }
            if case .camera(let axis) = row, (project.camera.x.isEmpty && project.camera.y.isEmpty) || track.isMuted {
                if axis == .x { return project.canvasWidth / 2 }
                if axis == .y { return project.canvasHeight / 2 }
            }
            return track.value(at: time)
        }
    }

    static func decodeScript(_ bytes: Data) throws -> String {
        guard (1...maximumBytes).contains(bytes.count), !bytes.contains(0), bytes.first != 0x1b,
              var content = String(data: bytes, encoding: .utf8) else { throw Problem.size }
        if content.first == "\u{FEFF}" { content.removeFirst() }
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              content.utf8.first != 0x1b else { throw Problem.size }
        return content
    }

    static func prepare(source: String, project: Project, playhead: Double, epoch: UUID, revision: Int) throws -> Preview {
        try Task.checkCancellation()
        guard source.utf8.count <= maximumBytes else { throw Problem.size }
        let script = try decodeScript(Data(source.utf8))
        let snapshot = try Snapshot(project)
        let last = max(0, Int(ceil(project.duration * project.frameRate - TimelineEditing.epsilon)) - 1)
        guard playhead.isFinite, playhead >= 0, playhead <= project.duration,
              let scene = aml_create() else { throw Problem.invalid }
        defer { aml_dispose(scene) }
        for target in snapshot.targets {
            guard !target.name.utf8.contains(0), target.name.utf8.count <= 256,
                  target.name.withCString({ aml_push_target(scene, target.kind, $0, snapshot.isEditable(target) ? 1 : 0,
                                                            target.topLevel ? 1 : 0, target.visible ? 1 : 0,
                                                            target.choices, target.flags(in:project)) }) > 0 else {
                throw Problem("对象名称过长或不受支持，请先改名。")
            }
        }
        let frame = min(last,Int((playhead * project.frameRate).rounded()))
        let result: Int32 = withExtendedLifetime(snapshot) {
            let reader = Unmanaged.passUnretained(snapshot).toOpaque()
            return script.withCString { cstr in
                aml_run_clock(scene, cstr, script.utf8.count, Int32(project.fps), Int32(project.frameClock.denominator), Int32(last), Int32(frame), reader) { user, id, ch, f, query in
                    guard let user, !Task.isCancelled else { return .nan }
                    return Unmanaged<Snapshot>.fromOpaque(user).takeUnretainedValue().sample(id,ch,f,query)
                }
            }
        }
        try Task.checkCancellation()
        guard result >= 0 else {
            let reason = String(cString: aml_error(scene))
            throw Problem("Lua 预演失败，工程未变更：\(reason)")
        }
        guard result > 0 else { throw Problem("脚本没有产生编辑指令，工程未变更。") }
        var candidate = project
        var changes: [Edit] = []
        var drafts: [TimelineChannel:Track] = [:]
        var keyBudget = 4_000_000
        var markerCount = 0
        var exposures = Set<UUID>()
        let titles = ["X","Y","旋转","缩放 X","缩放 Y","不透明度","变焦",
                      "对焦 Z","偏航","俯仰","滚转","水平环绕","垂直环绕","推轨","水平视角","切换索引"]
        for n in 0..<result {
            try Task.checkCancellation()
            guard let ptr = aml_edit(scene,n), let text = String(validatingUTF8: aml_text(ptr)) else { throw Problem.invalid }
            let edit = ptr.pointee, index = Int(edit.target) - 1
            let when = project.frameClock.seconds(Int(edit.frame))
            let point = "第 \(edit.frame) 帧"
            if edit.operation == 6 {
                markerCount += 1
                let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard markerCount<=128, (candidate.markers?.count ?? 0)<4096,
                      !name.isEmpty, name.count <= 64, name.rangeOfCharacter(from: .controlCharacters) == nil,
                      !candidate.markersList.contains(where: { $0.name == name && abs($0.time-when)<TimelineEditing.epsilon })
                else { throw Problem("标记重复、名称无效或标记数量超出限制。") }
                if candidate.markers == nil { candidate.markers = [] }
                candidate.markers?.append(Marker(time: when, name: name))
                changes.append(Edit(id: Int(n), target: "时间轴标记", detail: point + " · " + name, overwrites: false))
                continue
            }
            guard snapshot.targets.indices.contains(index) else { throw Problem.invalid }
            let target = snapshot.targets[index]
            guard snapshot.isEditable(target) else { throw Problem.invalid }
            let title = target.description + " [\(edit.target)]"
            if edit.operation == 5 {
                guard case .layer(let l) = target, let i = candidate.layerIndex(l.id),
                      !project.canRestoreLayerComp else { throw Problem("预览图层组合期间请先恢复或提交组合。") }
                let visible = edit.value != 0
                let wasVisible = candidate.layers[i].visible
                candidate.layers[i].visible = visible
                changes.append(Edit(id: Int(n),target: title, detail: visible ? "显示图层" : "隐藏图层", overwrites: visible != wasVisible))
                continue
            }
            guard let row = target.row(edit.channel) else { throw Problem.invalid }
            let isSwitch: Bool
            if case .switchLayer = row { isSwitch = true } else { isSwitch = false }
            let cel = isSwitch && (target.flags(in: project) & 1) == 1
            if drafts[row] == nil {
                if case .camera(let lens) = row, lens.track(in:project) == nil {
                    throw Problem("请先在工程中启用所需的多平面或三维镜头。")
                }
                if cel, case .switchLayer(let id) = row {
                    _ = try CelExposure.drawingLibrary(rootID:id,in:project)
                    exposures.insert(id)
                }
                guard let current = row.track(in: project), current.isDiscrete == isSwitch, current.keys.count <= 10_000,
                      current.modifier == nil, !snapshot.driven.contains(row) else {
                    throw Problem("「\(target.name)」的通道由约束、引用或修饰器控制，或数据超限，请更换目标。")
                }
                drafts[row] = current
            }
            guard let count = drafts[row]?.keys.count, keyBudget > count else { throw Problem("编辑工作量超限，请减少操作范围。") }
            keyBudget -= count+1
            let channel = titles[Int(edit.channel)]
            var message = "", replacement = false
            func update(_ track: inout Track) throws {
                if edit.operation == 3 {
                    guard !isSwitch else { throw Problem("离散切换轨道不能静音。") }
                    guard !track.keys.isEmpty else { throw Problem("无法静音空轨道。") }
                    replacement = track.isMuted != (edit.value != 0)
                    track.muted = edit.value == 0 ? nil : true
                    message = channel + (track.isMuted ? " · 静音" : " · 恢复")
                    return
                }
                let i = track.keys.firstIndex { abs($0.time - when) <= TimelineEditing.epsilon }
                let lead = channel + " · " + point
                switch edit.operation {
                case 1, 7:
                    let custom = edit.operation == 7
                    guard !track.isMuted, let ease=Easing(rawValue: text), (ease == .bezier) == custom,
                          edit.value.isFinite, row.valueRange.contains(edit.value) else {
                        throw Problem("第 \(n+1) 条指令的关键帧数值、缓动或静音状态不适用。")
                    }
                    if isSwitch {
                        guard ease == .linear, let v = Int(exactly: edit.value), v>=0, v<Int(target.choices) else {
                            throw Problem("切换索引须为实际子层的零基整数，不支持缓动。")
                        }
                        if cel && edit.frame == 0 { track.defaultValue = edit.value }
                    }
                    if custom {
                        guard (0...1).contains(edit.x1), (0...1).contains(edit.x2),
                              (-16...16).contains(edit.y1), (-16...16).contains(edit.y2) else {
                            throw Problem("贝塞尔控制点超限。")
                        }
                    }
                    let new = Keyframe(time:when,value:edit.value,easing:ease,
                                       cp1:custom ? Vec2(edit.x1,edit.y1) : nil,
                                       cp2:custom ? Vec2(edit.x2,edit.y2) : nil)
                    if let i {
                        replacement = true
                        message = lead + " · " + String(format: "%.6g → %.6g", track.keys[i].value, edit.value)
                        var key = new
                        key.id = track.keys[i].id
                        key.editorialLabel = track.keys[i].editorialLabel
                        track.keys[i] = key
                    } else {
                        guard track.keys.count < (cel ? 4_000 : 10_000) else { throw Problem("单轨键数量超限。") }
                        let pos = track.keys.firstIndex { $0.time > when } ?? track.keys.count
                        track.keys.insert(new, at: pos)
                        message = lead + " · 新增 " + String(format: "%.6g",edit.value)
                    }
                    if !isSwitch { message += " · " + ease.displayName }
                    if custom {
                        message += String(format:" (%.5g, %.5g) (%.5g, %.5g)",edit.x1,edit.y1,edit.x2,edit.y2)
                    }
                case 2:
                    if cel && edit.frame == 0 { throw CelExposure.Problem.first }
                    guard let i else { throw Problem("找不到要删除的键：\(lead)。") }
                    message = lead + " · 删除 " + String(format: "%.6g",track.keys[i].value)
                    replacement = true
                    track.remove(id: track.keys[i].id)
                case 4:
                    guard let i else { throw Problem("找不到要着色的键：\(lead)。") }
                    let label = Keyframe.EditorialLabel(rawValue: text)
                    guard text == "clear" || label != nil else { throw Problem("未知键颜色。") }
                    replacement = track.keys[i].editorialLabel != nil
                    track.keys[i].editorialLabel = label
                    message = lead + " · " + (label?.title ?? "清除颜色")
                default: throw Problem.invalid
                }
            }
            try update(&drafts[row]!)
            changes.append(Edit(id: Int(n), target: title, detail: message, overwrites: replacement))
        }
        for (row,track) in drafts {
            row.edit(in: &candidate) { $0 = track }
        }
        if drafts[.camera(.x)] != nil || drafts[.camera(.y)] != nil {
            let old = project.camera, new = candidate.camera
            if new.x.isEmpty != new.y.isEmpty &&
                (old.x.isEmpty == old.y.isEmpty || old.x.isEmpty != new.x.isEmpty) {
                throw Problem("相机位置需同时设置 X 和 Y 轨道，避免另一轴意外跳至原点。")
            }
        }
        for id in exposures { _ = try CelExposure.drawingLibrary(rootID:id,in:candidate) }
        try ProjectFile.validate(candidate)
        return Preview(base: project, candidate: candidate, source: source,
                       documentEpoch: epoch, revision: revision, edits: changes)
    }

    static func reviewed(_ preview: Preview, source: String, project: Project, epoch: UUID, revision: Int) throws -> Project {
        guard preview.documentEpoch == epoch, preview.revision == revision,
              preview.source.utf8.elementsEqual(source.utf8), preview.base == project else { throw Problem.stale }
        guard preview.changed else { throw Problem("预演未改变工程。") }
        return preview.candidate
    }
}
