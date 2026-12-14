import SwiftUI

extension StageLane.Kind {
    var icon: String {
        switch self {
        case .bone: return "figure.walk"
        case .audio: return "waveform"
        case .video: return "film"
        case .note: return "note.text"
        case .mesh: return "cube"
        }
    }
    var tint: Color {
        switch self {
        case .bone: return .mint
        case .audio: return .green
        case .video: return .cyan
        case .note: return .orange
        case .mesh: return .indigo
        }
    }
}

/// A strip is a control, not a keyframe. It lives next to, never in place of,
/// the actual key tracks, which remain editable in the ordinary timeline.
struct StageLaneStrip: View {
    @EnvironmentObject private var vm: AppModel
    let layer: Layer
    let labelWidth: CGFloat
    let pointsPerSecond: CGFloat
    @State private var inspect = false

    var body: some View {
        if let lane = layer.stageLane, let span = StageLanes.range(of: layer, in: vm.project) {
            let muted = StageLanes.isMuted(layer, in: vm.project)
            let active = !muted && span.contains(vm.currentTime)
            let start = CGFloat(min(span.lowerBound, vm.project.duration)) * pointsPerSecond
            let end = CGFloat(min(span.upperBound, vm.project.duration)) * pointsPerSecond
            Button {
                vm.pause()
                vm.selectLayer(layer.id)
                inspect = true
            } label: {
                HStack(spacing: 0) {
                    Label(layer.name, systemImage: lane.kind.icon)
                        .lineLimit(1).frame(width: labelWidth, alignment: .leading)
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(lane.kind.tint.opacity(active ? 0.42 : 0.18))
                                .frame(width: max(1, end - start), height: 22).offset(x: start)
                            Text(lane.text ?? lane.kind.title).lineLimit(1)
                                .frame(width: max(0, end - start - 12), alignment: .leading)
                                .offset(x: start + 6)
                            Rectangle().fill(Color.primary.opacity(0.7))
                                .frame(width: 1).offset(x: CGFloat(vm.currentTime) * pointsPerSecond)
                        }
                        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .leading)
                        .clipped()
                    }.padding(.trailing, 8)
                }
                .font(.caption2).frame(height: 30)
                .foregroundStyle(muted ? Color.secondary : Color.primary)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("timeline.stage." + layer.name)
            .sheet(isPresented: $inspect) { StageLanesSheet(initialID: layer.id).environmentObject(vm) }
            Divider2()
        }
    }
}

struct StageLanesSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let initialID: UUID?
    @State private var epoch: UUID?
    @State private var selection: UUID?
    @State private var kind: StageLane.Kind = .note
    @State private var name = ""
    @State private var note = ""
    @State private var source: UUID?
    @State private var start = "0"
    @State private var end = "1"
    @State private var offset = "0"
    @State private var rate = "1"
    @State private var loop = false
    @State private var problem: String?
    @State private var detach = false
    @State private var mixer = false

    private var lanes: [Layer] { vm.project.layers.filter { $0.stageLane != nil } }
    private var current: Layer? { vm.project.layer(selection) }
    private var clips: [AudioArrangement.Clip] { vm.project.audioArrangement?.clips ?? [] }
    private var sources: [Layer] {
        vm.project.layers.filter { $0.stageLane == nil && (kind == .mesh ? $0.meshStage != nil : $0.mediaSamples != nil) }
    }
    private var hasMedia: Bool { kind == .video || kind == .mesh }
    private var newLayer: Bool { selection == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("图层", selection: $selection) {
                        Text("新增专用图层").tag(nil as UUID?)
                        ForEach(lanes) { l in
                            Label(l.name, systemImage: l.stageLane?.kind.icon ?? "square").tag(Optional(l.id))
                        }
                    }.accessibilityIdentifier("stage.selection")
                    if newLayer {
                        Picker("类型", selection: $kind) {
                            ForEach(StageLane.Kind.allCases, id: \.self) { item in Text(item.title).tag(item) }
                        }.pickerStyle(.segmented).accessibilityIdentifier("stage.kind")
                        if !hasMedia { TextField("不重复的图层名", text: $name) }
                        sourcePicker
                    } else if let l = current, let lane = l.stageLane {
                        LabeledContent("类型", value: lane.kind.title)
                        if let root = lane.root { LabeledContent("骨架分支", value: vm.project.bone(root)?.name ?? "不可用") }
                        if let clip = lane.clip, let item = clips.first(where: { $0.id == clip }) {
                            LabeledContent("混音源", value: item.source.displayName)
                        }
                        let muted = StageLanes.isMuted(l, in: vm.project)
                        Button(muted ? "启用图层" : "停用图层") {
                            commit(.muted(layer: l.id, muted: !muted))
                        }.accessibilityIdentifier("stage.toggle")
                    }
                }
                if kind == .note {
                    Section("编辑注记 · 不会烧录进成片") {
                        TextField("例如：开门后停两拍", text: $note, axis: .vertical).lineLimit(2...8)
                        if let l = current { Button("保存注记") { commit(.text(layer: l.id, text: note)) } }
                    }
                }
                if current != nil || kind == .note { rangeSection }
                if hasMedia, let l = current, l.stagePeriod != nil { playbackSection(l) }
                if kind == .audio {
                    Section {
                        Button("打开混音台") { mixer = true }
                    } footer: {
                        Text("与混音台共用片段，编辑后请在混音台试听并应用。播放和导出使用最近一次已应用的混音。")
                    }
                }
                if newLayer {
                    Button("添加\(kind.title)图层") { create() }
                        .disabled(kind != .note && source == nil)
                        .accessibilityIdentifier("stage.create")
                } else if current != nil {
                    Button(kind == .note ? "删除注记" : "解除专用图层", role: .destructive) { detach = true }
                }
                let active = StageLanes.notes(in: vm.pose)
                if !active.isEmpty {
                    Section("当前注记 · \(vm.frameLabel)") {
                        ForEach(active) { l in Text(l.stageLane?.text ?? "") }
                    }
                }
            }
            .navigationTitle("专用图层")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } } }
            .onAppear {
                guard epoch == nil else { return }
                vm.pause(); epoch = vm.documentEpoch
                selection = lanes.first(where: { $0.id == initialID })?.id
                refresh()
            }
            .onChange(of: selection) { _, _ in refresh() }
            .onChange(of: kind) { _, _ in if newLayer { source = nil } }
            .onChange(of: vm.documentEpoch) { _, _ in dismiss() }
            .sheet(isPresented: $mixer, onDismiss: { refresh() }) { AudioMixerSheet().environmentObject(vm) }
            .confirmationDialog(kind == .note ? "删除注记？" : "解除专用图层？保留骨架、混音片段和媒体原轨。",
                                isPresented: $detach) {
                Button("确认", role: .destructive) { if let id = selection { commit(.detach(layer: id)) } }
            }
            .alert("未修改", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("好", role: .cancel) {}
            } message: { Text(problem ?? "") }
        }
    }

    @ViewBuilder private var sourcePicker: some View {
        switch kind {
        case .note: EmptyView()
        case .bone:
            Picker("骨架分支", selection: $source) {
                Text("选择根骨骼").tag(nil as UUID?)
                ForEach(vm.project.orderedBones.filter { !$0.isIKTarget }) { b in Text(b.name).tag(Optional(b.id)) }
            }
            Text("停用时同时停用整条分支的求解、智能骨驱动及绑定画面。").font(.caption)
        case .audio:
            Picker("混音片段", selection: $source) {
                Text("选择片段").tag(nil as UUID?)
                ForEach(clips) { c in Text("\(c.source.displayName) · \(String(format: "%.2f", c.start))s").tag(Optional(c.id)) }
            }
        case .mesh, .video:
            Picker("已有素材轨", selection: $source) {
                Text("选择素材").tag(nil as UUID?)
                ForEach(sources) { l in Text(l.name).tag(Optional(l.id)) }
            }
            if sources.isEmpty {
                Text(kind == .mesh ? "先在图层 + 菜单创建三维网格。" : "先在图层 + 菜单导入视频抽帧。").font(.caption)
            }
        }
    }

    private var rangeSection: some View {
        Section("工程时间 · 秒") {
            HStack {
                Button("跳至入点") { if let value = number(start) { vm.scrub(to: value) } }
                Spacer()
                Text(vm.frameLabel).monospacedDigit().font(.caption)
                Spacer()
                Button("跳至出点") { if let value = number(end) { vm.scrub(to: value) } }
            }.buttonStyle(.borderless)
            field("入点", $start)
            field("出点（不含）", $end)
            if let selected = selection {
                Button("应用时间范围") {
                    guard let a = number(start), let b = number(end) else { problem = StageLane.Problem.span.localizedDescription; return }
                    commit(.range(layer: selected, start: a, end: b))
                }.accessibilityIdentifier("stage.range")
            }
        }
    }
    private func playbackSection(_ l: Layer) -> some View {
        Section("素材时间 · 秒") {
            LabeledContent("单次时长", value: String(format: "%.3f", l.stagePeriod ?? 0))
            if let cut = l.stageLane?.playback?.window {
                Text("样本 \(cut.first)–\(cut.last) · " + (cut.reverse ? "倒放" : "正放") +
                    (cut.sound == nil ? "" : " · 原声配对。请在图层 + → 电影片段中同步重剪。"))
                    .font(.footnote)
            }
            field("片段内起点", $offset)
            field("速度倍率", $rate)
            Toggle("循环播放", isOn: $loop)
            Button("应用播放设置") {
                guard let a = number(offset), let r = number(rate) else { problem = StageLane.Problem.playback.localizedDescription; return }
                commit(.playback(layer: l.id, offset: a, rate: r, loop: loop))
            }.accessibilityIdentifier("stage.playback")
        }
    }
    private func field(_ title: String, _ binding: Binding<String>) -> some View {
        HStack {
            Text(title)
            TextField(title, text: binding).multilineTextAlignment(.trailing).keyboardType(.decimalPad)
        }
    }
    private func number(_ string: String) -> Double? {
        Double(string.replacingOccurrences(of: ",", with: "."))
    }
    private func refresh() {
        guard let l = current, let lane = l.stageLane, let span = StageLanes.range(of: l, in: vm.project) else {
            selection = nil; source = nil; name = ""; note = ""
            start = String(vm.currentTime < vm.project.duration ? vm.currentTime : 0)
            end = String(vm.project.duration)
            return
        }
        kind = lane.kind; note = lane.text ?? ""
        start = String(span.lowerBound); end = String(span.upperBound)
        if let p = lane.playback { rate = String(p.rate); offset = String(p.offset); loop = p.loop }
    }
    private func create() {
        switch kind {
        case .note:
            guard let a = number(start), let b = number(end) else { problem = StageLane.Problem.span.localizedDescription; return }
            commit(.note(name: name, text: note, start: a, end: b))
        case .bone: if let source { commit(.bone(name: name, root: source)) }
        case .audio:
            guard let slot = clips.firstIndex(where: { $0.id == source }) else { problem = StageLane.Problem.source.localizedDescription; return }
            commit(.audio(name: name, clip: slot))
        case .mesh: if let source { commit(.mesh(layer: source)) }
        case .video: if let source { commit(.video(layer: source)) }
        }
    }
    private func commit(_ edit: StageLanes.Edit) {
        guard vm.documentEpoch == epoch else { dismiss(); return }
        do {
            let id = try vm.editStageLane(edit)
            let target = vm.project.layer(id)?.stageLane == nil ? nil : id
            selection = target
            vm.selectLayer(target)
            refresh()
        } catch { problem = error.localizedDescription }
    }
}
