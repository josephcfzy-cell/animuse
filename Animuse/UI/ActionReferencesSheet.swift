import SwiftUI

private func actionNumber(_ value: String) -> Double? {
    let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
    guard let n = Double(normalized), n.isFinite else { return nil }
    return n
}

private struct ActionNumberField: View {
    let title: String
    @Binding var value: String
    var body: some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            TextField("数值", text: $value)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .monospacedDigit().accessibilityLabel(title)
        }
    }
}

struct ActionReferencesSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var message = ""
    @State private var cycleID: UUID?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "playhead")
                    Slider(value: Binding(get: { vm.currentTime }, set: { vm.scrub(to: $0) }),
                           in: 0...max(0.001, vm.project.duration)).accessibilityLabel("预览时间")
                    Text(vm.frameLabel).font(.caption.monospacedDigit())
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .animuseGlass(cornerRadius: 18)
                .padding(.horizontal).padding(.vertical, 6)
                List {
                    Section {
                        NavigationLink {
                            CaptureSourceForm(source: nil, duration: vm.project.duration)
                        } label: {
                            Label("保存时间段为动作", systemImage: "plus.circle")
                        }
                        .accessibilityIdentifier("actions.capture")
                        NavigationLink {
                            ImportPortableAction()
                        } label: {
                            Label("导入动作包", systemImage: "square.and.arrow.down")
                        }
                        .accessibilityIdentifier("actionpack.import")
                        NavigationLink {
                            ImportPortableAction(moho: true)
                        } label: {
                            Label("从 Moho 工程提取动作", systemImage: "square.and.arrow.down.on.square")
                        }
                        .accessibilityIdentifier("actionpack.moho")
                        ForEach(vm.project.actionList) { clip in
                            NavigationLink {
                                SourceActionEditor(clipID: clip.id)
                            } label: {
                                HStack {
                                    Text(clip.name)
                                    Spacer()
                                    let uses = vm.project.actionInstanceList.filter { $0.clipID == clip.id }.count
                                    Text(String(format: "%.2fs · %d 个引用", clip.duration, uses))
                                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityIdentifier("actions.source." + clip.name)
                        }
                    } header: {
                        Text("源动作")
                    } footer: {
                        Text("打开一个动作即可添加引用或修改源关键帧。引用会跟随源动作更新；复制到时间线的关键帧保持独立。")
                    }
                    Section {
                        if vm.project.actionInstanceList.isEmpty {
                            Text("尚未放置动作引用").foregroundStyle(.secondary)
                        }
                        ForEach(vm.project.actionInstanceList) { item in
                            if let clip = vm.project.actionList.first(where: { $0.id == item.clipID }) {
                                reference(item, source: clip)
                            }
                        }
                    } header: {
                        Text("引用顺序 · 从上到下混合")
                    } footer: {
                        Text("同一通道按列表顺序混合，越靠下优先级越高。左右滑动时间条可预览，长按引用可暂停、排序或移除。")
                    }
                }
            }
            .navigationTitle("动作引用")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("actions.done")
                }
            }
            .alert("无法编辑动作", isPresented: Binding(get: { !message.isEmpty },
                   set: { if !$0 { message = "" } })) {
                Button("好", role: .cancel) {}
            } message: { Text(message) }
        }
        .animuseAppearance().tint(Theme.accent)
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        .sheet(isPresented:Binding(get:{cycleID != nil},set:{if !$0 {cycleID=nil}})) {
            if let cycleID { ActionCycleSheet(actionID:cycleID).environmentObject(vm) }
        }
    }

    private func reference(_ item: ActionInstance, source: ActionClip) -> some View {
        let active = item.localTime(at: vm.currentTime, length: source.duration) != nil
        return NavigationLink {
            PlacementForm(clip: source, previous: item, at: item.start)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Image(systemName: item.muted ? "pause.circle" : (active ? "play.circle.fill" : "link"))
                        .foregroundStyle(active ? Theme.green : Theme.secondary)
                    Text(item.name).fontWeight(.medium)
                    Spacer()
                    Text(source.name).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(String(format:"%.2f–%.2fs · %.0f%% · ",item.start,item.end,item.weight*100) +
                     (item.cycle.map { $0.mode.title+String(format:" %.2f×",$0.rate) } ?? "×\(item.repeats)"))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                GeometryReader { proxy in
                    let length = max(vm.project.duration, 0.001)
                    let left = min(1.0, item.start / length)
                    let right = min(1.0, item.end / length)
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.cardHighlight)
                        Capsule().fill(active ? Theme.green : (item.muted ? Theme.secondary : Theme.accent))
                            .frame(width: proxy.size.width * CGFloat(max(0, right - left)))
                            .offset(x: proxy.size.width * CGFloat(left))
                        Rectangle().fill(.white).frame(width: 2)
                            .offset(x: proxy.size.width * CGFloat(vm.currentTime / length))
                    }
                }
                .frame(height: 7)
            }
        }
        .accessibilityIdentifier("actions.instance." + item.name)
        .contextMenu {
            Button("跳到起点") { vm.scrub(to: item.start) }
            Button("编辑动作循环…") { cycleID=item.id }.accessibilityIdentifier("actionCycle.open")
            Button(item.muted ? "恢复引用" : "暂停引用") { perform(.mute(item.id)) }
            Button("上移") { perform(.move(id: item.id, offset: -1)) }
                .disabled(vm.project.actionInstanceList.first?.id == item.id)
            Button("下移") { perform(.move(id: item.id, offset: 1)) }
                .disabled(vm.project.actionInstanceList.last?.id == item.id)
            Button("移除引用", role: .destructive) { perform(.remove(item.id)) }
        }
    }

    private func perform(_ edit: ActionPlacementEdit) {
        do { try vm.applyActionPlacement(edit) }
        catch { message = error.localizedDescription }
    }
}

private struct SourceActionEditor: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let clipID: UUID
    @State private var message = ""
    @State private var deleting = false

    var body: some View {
        if let clip = vm.project.actionList.first(where: { $0.id == clipID }) {
            let rows = clip.editableRows(in: vm.project)
            let uses = vm.project.actionInstanceList.filter { $0.clipID == clipID }.count
            List {
                Section {
                    NavigationLink {
                        PlacementForm(clip: clip, previous: nil, at: vm.currentTime)
                    } label: {
                        Label("在当前时间添加引用", systemImage: "link.badge.plus")
                    }
                    .disabled(rows.isEmpty).accessibilityIdentifier("actions.link")
                    Button {
                        do {
                            try vm.applyActionPlacement(.copy(clip: clipID, at: vm.currentTime))
                            dismiss()
                        } catch { message = error.localizedDescription }
                    } label: {
                        Label("复制关键帧到时间线", systemImage: "doc.on.doc")
                    }
                    .disabled(rows.isEmpty)
                    .accessibilityIdentifier("actions.copy")
                    NavigationLink("用时间段更新源动作") {
                        CaptureSourceForm(source: clip, duration: vm.project.duration)
                    }
                    NavigationLink {
                        ImportPortableAction(localSourceID:clip.id)
                    } label: {
                        Label("在本工程重定向…", systemImage:"arrow.triangle.branch")
                    }
                    .disabled(rows.isEmpty).accessibilityIdentifier("actionpack.retarget")
                    ExportPortableAction(clip: clip)
                    if !message.isEmpty { Text(message).foregroundStyle(Theme.red) }
                } footer: {
                    Text("修改源动作会同时改变 \(uses) 个引用，不会修改已复制到时间线的关键帧。")
                }
                Section("源关键帧 · \(rows.count) 条通道") {
                    if rows.isEmpty { Text("源动作没有可编辑的目标。可从时间线重新选取一段。") }
                    ForEach(rows) { row in
                        DisclosureGroup(row.title + " · \(row.track.keys.count)") {
                            if !row.track.isDiscrete || TimelineEditing.drawingChannel(row.channel,track:row.track,in:vm.project) {
                                NavigationLink {
                                    SourceTrackForm(clipID:clipID,row:row)
                                } label: {
                                    Label((row.track.isDiscrete ? "换画" : (row.track.modifier?.name ?? "无修饰")) + (row.track.isMuted ? " · 已静音" : " · 编辑轨道"),
                                          systemImage:"slider.horizontal.3")
                                }.accessibilityIdentifier("actions.track")
                            }
                            NavigationLink {
                                SourceKeyForm(clipID:clipID,row:row,key:Keyframe(time:0,value:row.track.defaultValue),inserting:true)
                            } label: { Label("插入关键帧",systemImage:"plus.diamond") }
                            .accessibilityIdentifier("actions.key.insert")
                            ForEach(row.track.keys) { key in
                                NavigationLink {
                                    SourceKeyForm(clipID: clipID, row: row, key: key)
                                } label: {
                                    Text(String(format: "%.3fs  ·  %.4g", key.time, key.value))
                                        .font(.callout.monospacedDigit())
                                }
                            }
                        }
                    }
                }
                Section {
                    Button("删除源动作", role: .destructive) { deleting = true }.disabled(uses > 0)
                } footer: {
                    if uses > 0 { Text("请先移除现有引用，再删除源动作。") }
                }
            }
            .navigationTitle(clip.name)
            .confirmationDialog("删除源动作？", isPresented: $deleting, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    do { try vm.applyActionPlacement(.deleteSource(clipID)); dismiss() }
                    catch { message = error.localizedDescription }
                }
            }
        } else { Text("源动作已移除") }
    }
}

private struct CaptureSourceForm: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let source: ActionClip?
    @State private var name = ""
    @State private var from = "0"
    @State private var to: String
    @State private var message = ""
    @State private var confirming = false

    init(source: ActionClip?, duration: Double) {
        self.source = source
        _to = State(initialValue: String(min(source?.duration ?? duration, duration)))
    }

    var body: some View {
        Form {
            Section {
                if let source { LabeledContent("源动作", value: source.name) }
                else { TextField("新动作名", text: $name).accessibilityIdentifier("actions.capture.name") }
                ActionNumberField(title: "起点（秒）", value: $from)
                ActionNumberField(title: "终点（秒）", value: $to)
                if !message.isEmpty { Text(message).foregroundStyle(Theme.red) }
            } footer: {
                Text("只读取所选范围内原有的骨骼、图层变换、不透明度和切换关键帧。不录入其他动作引用、镜头、点形变或音频。")
            }
            Button(source == nil ? "保存为源动作" : "更新源动作") {
                if source != nil { confirming = true } else { save() }
            }
            .accessibilityIdentifier("actions.capture.save")
        }
        .navigationTitle(source == nil ? "保存时间段" : "更新源动作")
        .confirmationDialog("用这段关键帧替换源动作？", isPresented: $confirming, titleVisibility: .visible) {
            Button("替换并更新所有引用", role: .destructive) { save() }
        }
    }

    private func save() {
        guard let start = actionNumber(from), let end = actionNumber(to) else {
            message = ActionInstanceError.invalidRange.localizedDescription
            return
        }
        do {
            if let source { try vm.applyActionPlacement(.refresh(id: source.id, from: start, to: end)) }
            else {
                let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !vm.project.actionList.contains(where: { $0.name.caseInsensitiveCompare(title) == .orderedSame }) else {
                    message = "已有同名动作。请换个名称，或在该动作中选择更新。"
                    return
                }
                try vm.applyActionPlacement(.capture(name: title, from: start, to: end))
            }
            dismiss()
        } catch { message = error.localizedDescription }
    }
}

private struct PlacementForm: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let clip: ActionClip
    let previous: ActionInstance?
    @State private var name: String
    @State private var start: String
    @State private var span: String
    @State private var weight: Double
    @State private var repeats: Int
    @State private var isolatedName = ""
    @State private var message = ""

    init(clip: ActionClip, previous: ActionInstance?, at time: Double) {
        self.clip = clip
        self.previous = previous
        _name = State(initialValue: previous?.name ?? "")
        _start = State(initialValue: String(time))
        _span = State(initialValue: String(previous?.duration ?? clip.duration))
        _weight = State(initialValue: previous?.weight ?? 1)
        _repeats = State(initialValue: previous?.repeats ?? 1)
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("源动作", value: clip.name)
                TextField("引用名称，例如：第二次挥手", text: $name).accessibilityIdentifier("actions.placement.name")
                ActionNumberField(title: "起点（秒）", value: $start)
                ActionNumberField(title: "总时长（秒）", value: $span)
                Stepper("重复 \(repeats) 次", value: $repeats, in: 1...64)
                HStack {
                    Text("权重")
                    Slider(value: $weight, in: 0...1, step: 0.01).accessibilityLabel("引用权重")
                    Text(weight, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }
                if !message.isEmpty { Text(message).foregroundStyle(Theme.red) }
            } footer: {
                Text("总时长包括全部重复。超出片尾会自动延长工程（最多 600 秒）。引用在结束后不再覆盖原关键帧。切换图层在权重达到 50% 时接管。")
            }
            Button(previous == nil ? "添加引用" : "保存修改") { save() }
                .accessibilityIdentifier("actions.placement.save")
            if let previous {
                Button(previous.muted ? "恢复引用" : "暂停引用") { apply(.mute(previous.id)) }
                Section {
                    TextField("独立源名称", text:$isolatedName).accessibilityIdentifier("actions.isolate.name")
                    Button("仅此引用改用独立源") { apply(.isolate(id:previous.id,name:isolatedName)) }
                        .disabled(isolatedName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("actions.isolate.save")
                } footer: {
                    Text("复制当前已保存源的全部通道。保留时长、权重、循环和顺序；之后可单独编辑。上方尚未保存的参数不会一并写入。")
                }
                Button("移除引用", role: .destructive) { apply(.remove(previous.id)) }
            }
        }
        .navigationTitle(previous == nil ? "新引用" : "编辑引用")
    }

    private func save() {
        guard let t = actionNumber(start), let duration = actionNumber(span) else {
            message = ActionInstanceError.invalid.localizedDescription
            return
        }
        if let previous {
            apply(.update(id: previous.id, name: name, start: t, duration: duration, weight: weight, repeats: repeats))
        } else {
            apply(.place(clip: clip.id, name: name, start: t, duration: duration, weight: weight, repeats: repeats))
        }
    }

    private func apply(_ edit: ActionPlacementEdit) {
        do { try vm.applyActionPlacement(edit); dismiss() }
        catch { message = error.localizedDescription }
    }
}

private struct SourceKeyForm: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let clipID: UUID
    let row: SourceActionRow
    let key: Keyframe
    @State private var time: String
    @State private var value: String
    @State private var easing: Easing
    @State private var message = ""

    let inserting: Bool
    @State private var label: String
    @State private var cp1x: String
    @State private var cp1y: String
    @State private var cp2x: String
    @State private var cp2y: String
    @State private var deleting = false

    init(clipID: UUID, row: SourceActionRow, key: Keyframe, inserting: Bool = false) {
        self.inserting = inserting
        _label = State(initialValue:key.editorialLabel?.rawValue ?? "")
        _cp1x = State(initialValue:String(key.cp1?.x ?? 0.42))
        _cp1y = State(initialValue:String(key.cp1?.y ?? 0))
        _cp2x = State(initialValue:String(key.cp2?.x ?? 0.58))
        _cp2y = State(initialValue:String(key.cp2?.y ?? 1))
        self.clipID = clipID; self.row = row; self.key = key
        _time = State(initialValue: String(key.time))
        _value = State(initialValue: String(key.value))
        _easing = State(initialValue: key.easing)
    }

    var body: some View {
        Form {
            Section {
                Text(row.title)
                ActionNumberField(title: "动作内时间（秒）", value: $time)
                ActionNumberField(title: row.track.isDiscrete ? "子图层编号（从 0 起）" : "数值", value: $value)
                if !row.track.isDiscrete {
                    Picker("缓动", selection: $easing) {
                        ForEach(Easing.allCases, id: \.self) { e in Text(e.displayName).tag(e) }
                    }
                    if easing == .bezier {
                        ActionNumberField(title:"出柄 X（0–1）",value:$cp1x)
                        ActionNumberField(title:"出柄 Y（±16）",value:$cp1y)
                        ActionNumberField(title:"入柄 X（0–1）",value:$cp2x)
                        ActionNumberField(title:"入柄 Y（±16）",value:$cp2y)
                    }
                }
                Picker("关键帧标签",selection:$label) {
                    Text("无").tag("")
                    ForEach(Keyframe.EditorialLabel.allCases,id:\.rawValue) { Text($0.title).tag($0.rawValue) }
                }
                if !message.isEmpty { Text(message).foregroundStyle(Theme.red) }
            } footer: {
                Text("修改将同步至此源动作的所有引用。")
            }
            Button("保存源关键帧") {
                guard let t = actionNumber(time), let v = actionNumber(value) else {
                    message = ActionInstanceError.invalidKey.localizedDescription
                    return
                }
                var updated = key
                updated.time = t; updated.value = v; updated.easing = easing
                updated.editorialLabel = Keyframe.EditorialLabel(rawValue:label)
                if easing == .bezier && !row.track.isDiscrete {
                    guard let x1 = actionNumber(cp1x), let y1 = actionNumber(cp1y),
                          let x2 = actionNumber(cp2x), let y2 = actionNumber(cp2y) else {
                        message = ActionInstanceError.invalidKey.localizedDescription
                        return
                    }
                    updated.cp1 = Vec2(x1,y1); updated.cp2 = Vec2(x2,y2)
                }
                commit(inserting ? .insert(updated) : .change(updated))
            }
            .accessibilityIdentifier("actions.key.save")
            if !inserting && row.track.keys.count > 1 {
                Button("删除源关键帧",role:.destructive) { deleting = true }
                    .accessibilityIdentifier("actions.key.remove")
            }
        }
        .navigationTitle(inserting ? "插入源关键帧" : "编辑源关键帧")
        .confirmationDialog("删除此键会影响全部引用",isPresented:$deleting,titleVisibility:.visible) {
            Button("删除源关键帧",role:.destructive) { commit(.remove(key.id)) }
        }
    }
    private func commit(_ edit: SourceActionEdit) {
        do {
            guard let current = vm.project.actionList.first(where:{ $0.id == clipID }),
                  current.editableRows(in:vm.project).first(where:{ $0.channel == row.channel })?.track == row.track
            else { throw ActionInstanceError.missing }
            try vm.applyActionPlacement(.editTrack(clip:clipID,row:row.channel,edit:edit))
            dismiss()
        } catch { message = error.localizedDescription }
    }
}

private struct SourceTrackForm: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let clipID: UUID
    let row: SourceActionRow
    @State private var mode: String
    @State private var amplitude = "1"
    @State private var seed = "17"
    @State private var decay = "0.25"
    @State private var message = ""

    init(clipID:UUID,row:SourceActionRow) {
        self.clipID = clipID; self.row = row
        _mode = State(initialValue:row.track.modifier?.name ?? "无")
        switch row.track.modifier {
        case let .noise(a,s): _amplitude = State(initialValue:String(a)); _seed = State(initialValue:String(s))
        case let .bounce(d): _decay = State(initialValue:String(d))
        default: break
        }
    }

    var body: some View {
        Form {
            Section {
                Text(row.title)
                if !row.track.isDiscrete {
                    Picker("修饰器",selection:$mode) {
                        ForEach(["无","往复","弹跳","随机","平滑"],id:\.self) { Text($0).tag($0) }
                    }
                    if mode == "弹跳" { ActionNumberField(title:"衰减（0–1）",value:$decay) }
                    if mode == "随机" {
                        ActionNumberField(title:"振幅",value:$amplitude)
                        ActionNumberField(title:"种子",value:$seed)
                    }
                    Button("保存修饰器") { save() }.accessibilityIdentifier("actions.track.modifier")
                }
                if !message.isEmpty { Text(message).foregroundStyle(Theme.red) }
            } footer: {
                Text(row.track.isDiscrete ? "换画是离散通道，只能切换静音，不套用数值修饰器。" : "修饰器作用于整条源通道，至少需要两个键。独立副本及主线原键不会变化。")
            }
            Section {
                Button(row.track.isMuted ? "恢复源通道" : "静音源通道") { commit(.mute(!row.track.isMuted)) }
                    .accessibilityIdentifier("actions.track.mute")
            } footer: { Text("只切换静音，不保存上方改动。静音后各引用改用下方通道，不删除源键。") }
        }.navigationTitle("源通道")
    }
    private func save() {
        switch mode {
        case "无": commit(.modifier(nil))
        case "平滑": commit(.modifier(.smooth))
        case "往复": commit(.modifier(.oscillate))
        case "弹跳":
            guard let d = actionNumber(decay) else { message = "请填写衰减"; return }
            commit(.modifier(.bounce(decay:d)))
        case "随机":
            guard let a = actionNumber(amplitude), let s = Int(seed) else { message = "请填写振幅和整数种子"; return }
            commit(.modifier(.noise(amplitude:a,seed:s)))
        default: break
        }
    }
    private func commit(_ edit:SourceActionEdit) {
        do {
            guard let current = vm.project.actionList.first(where:{ $0.id == clipID }),
                  current.editableRows(in:vm.project).first(where:{ $0.channel == row.channel })?.track == row.track
            else { throw ActionInstanceError.missing }
            try vm.applyActionPlacement(.editTrack(clip:clipID,row:row.channel,edit:edit))
            dismiss()
        } catch { message = error.localizedDescription }
    }
}
