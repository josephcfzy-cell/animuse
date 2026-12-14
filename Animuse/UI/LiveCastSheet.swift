import Combine
import SwiftUI
import UniformTypeIdentifiers

private struct LiveCastDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(_ draft: LiveCast.Draft) throws { data = try LiveCast.encode(draft) }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw LiveCast.Issue.packet }
        _ = try LiveCast.decode(bytes)
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Opening the editor (including by a reviewed AI handoff) never opens a
/// sensor or file. Rehearsal, device acquisition, commit and export are separate.
@MainActor
struct LiveCastSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @StateObject private var m = LiveCastMonitor()
    @State private var selecting = false
    @State private var saving = false
    @State private var document: LiveCastDocument?
    private let timer = Timer.publish(every: 1.0/60, on: .main, in: .common).autoconnect()
    var onCommit: (() -> Void)? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    preview
                    if !m.message.isEmpty {
                        Text(m.message).foregroundStyle(.red).font(.footnote)
                            .accessibilityIdentifier("cast.message")
                    }
                }
                switch m.phase {
                case .idle: setup
                case .live, .recording: capture
                case .opening, .processing:
                    Section {
                        ProgressView(m.phase == .opening ? "正在启动所选设备…" : "正在生成分轨…")
                        Button("取消") { m.cancel() }
                    }
                case .review:
                    if let draft = m.draft { review(draft) }
                case .stale: EmptyView()
                }
            }
            .navigationTitle("多人合演")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { m.close(); dismiss() }.accessibilityIdentifier("cast.close")
                }
                if m.phase == .review && !m.standalone {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("写入全部轨道") {
                            if m.apply(vm) { onCommit?(); dismiss() }
                        }.accessibilityIdentifier("cast.commit")
                    }
                }
            }
        }
        .onAppear { m.bind(vm) }
        .onReceive(timer) { _ in if scene == .active { m.tick() } }
        .onChange(of: scene) { _, state in
            if state != .active { m.interrupt(background: state == .background) }
        }
        .onChange(of: vm.documentEpoch) { _, _ in m.invalidate(vm) }
        .onChange(of: vm.revision) { _, _ in m.invalidate(vm) }
        .onDisappear { m.close() }
        .fileImporter(isPresented: $selecting, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): m.read(url)
            case .failure(let error): m.message = error.localizedDescription
            }
        }
        .fileExporter(isPresented: $saving, document: document, contentType: .json,
                      defaultFilename: "Animuse.cast.json") { result in
            if case .failure(let error) = result { m.message = error.localizedDescription }
            document = nil
        }
    }

    private var preview: some View {
        ZStack {
            Checkerboard()
            if let image = m.image {
                Image(uiImage: image).resizable().scaledToFit()
                    .accessibilityLabel("合演画面").accessibilityIdentifier("cast.image")
            } else if m.renderFailure {
                Text("预览失败，请检查渲染设备及画稿。").font(.footnote).padding().background(.regularMaterial)
            } else if m.phase != .stale { ProgressView() }
        }
        .frame(height: 172)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .listRowInsets(EdgeInsets())
    }

    @ViewBuilder private var setup: some View {
        if let packet = m.packet {
            Section("按文件顺序重新绑定") {
                ForEach(packet.lanes.indices, id: \.self) { i in
                    Text("角色 \(i+1) · " + packet.lanes[i].description)
                }
                TextField("动作组名称", text: $m.name)
                Button("在当前工程中预演") { m.rebind() }.accessibilityIdentifier("cast.rebind")
                Button("退出重新绑定") { m.reset() }
                Text("导入只写入文件中已有通道，不使用传感器。可在下方更换目标，不改原工程的素材。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            Section {
                Stepper("轨道数：\(m.count)", value: $m.count, in: 2...4)
                TextField("动作组名称", text: $m.name)
                HStack {
                    Button("启动所选输入") { m.open() }.buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("cast.open")
                    Spacer()
                    Button("模拟 2 秒") { m.demo() }.buttonStyle(.bordered)
                        .accessibilityIdentifier("cast.demo")
                }
                Text("输入：" + m.routes.prefix(m.count).map { $0.source.title }.joined(separator: "、"))
                Text("本机最多追踪 \(PerformanceInputs.faceCapacity) 张脸；已连接扩展手柄 \(PerformanceInputs.padCount) 个。")
                    .font(.footnote).foregroundStyle(.secondary)
            } footer: {
                Text("启动前请取得所有参与者同意。仅在本机采集所选输入，不保存或上传原图、录音或面部网格；模拟不用设备。")
            }
            Section("独立播放器 · 无需绑定") {
                Button("试播双人示例") { m.example() }.accessibilityIdentifier("cast.example")
                Button("打开合演包…") { selecting = true }.accessibilityIdentifier("cast.openFile")
            }
        }
        ForEach(0..<m.count, id: \.self) { i in
            CastBindings(project: m.base, index: i, importing: m.packet != nil, route: $m.routes[i])
        }
    }

    private func activeRoute(_ i: Int) -> FacePerformance.Route {
        if let draft = m.draft, draft.routes.indices.contains(i) { return draft.routes[i] }
        return m.routes[i]
    }

    @ViewBuilder private var capture: some View {
        Section(m.draft == nil ? "同步录制" : "单轨补录 · 其余角色伴演") {
            ForEach(Array(m.armed.enumerated()), id: \.offset) { item in
                let level = m.levels.indices.contains(item.offset) ? m.levels[item.offset] : -1
                HStack {
                    Text("角色 \(item.element + 1) · " + activeRoute(item.element).source.title)
                    Spacer()
                    if level < 0 { Text("等待信号").foregroundStyle(.secondary) }
                    else { ProgressView(value: level).frame(maxWidth: 105).accessibilityLabel("张口") }
                }
            }
            if m.phase == .live {
                if m.armed.contains(where: { activeRoute($0).source == .face }) {
                    Button("一起校准中性表情") { m.calibrate() }.disabled(!m.ready)
                    Text("多人面捕按首个同框画面的相机横坐标排序，随后锁定追踪标识。请依次眨眼核对角色，映射错误就停止并调整。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("开始录制") { m.record() }.disabled(!m.canRecord)
                    .accessibilityIdentifier("cast.record")
            } else {
                Text(String(format: "%.2f / %.2f 秒", m.time, m.draft?.duration ?? 30))
                    .font(.body.monospacedDigit())
                if m.draft == nil {
                    Button("停止并预览") { m.finish() }.disabled(m.time < 0.1)
                        .accessibilityIdentifier("cast.stop")
                } else {
                    Text("录满原片时长后自动结束。").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Button("停止输入并放弃本次录制", role: .destructive) { m.cancel() }
                .accessibilityIdentifier("cast.cancel")
        }
        ForEach(m.armed, id: \.self) { i in
            if activeRoute(i).source == .touch {
                CastTouch(index: i, route: activeRoute(i), signal: $m.touches[i])
            }
        }
    }

    @ViewBuilder private func review(_ draft: LiveCast.Draft) -> some View {
        Section {
            Text("\(draft.clips.count) 位角色 · \(draft.frames) 帧 · \(draft.keyCount) 个关键帧")
                .accessibilityIdentifier("cast.stats")
            HStack {
                Button(m.playing ? "暂停" : "循环") { m.play() }
                    .buttonStyle(.bordered).accessibilityIdentifier("cast.play")
                Slider(value: Binding(get: { m.time }, set: { m.seek($0) }), in: 0...draft.duration)
                    .accessibilityLabel("合演时间")
                Text(String(format: "%.2fs",m.time)).font(.caption.monospacedDigit())
            }
            ForEach(draft.clips.indices, id: \.self) { i in
                HStack {
                    Toggle("轨 \(i+1) · \(LiveCast.countKeys(draft.clips[i])) 键",
                           isOn: Binding(get: { !m.muted.contains(i) }, set: { _ in m.mute(i) }))
                        .accessibilityIdentifier("cast.audition.\(i)")
                    if !m.standalone {
                        Button("补录 · " + draft.routes[i].source.title) { m.open(retake:i) }
                            .buttonStyle(.bordered).accessibilityIdentifier("cast.retake.\(i)")
                    }
                }
            }
        } header: { Text(m.origin) } footer: {
            Text(m.standalone ? "仅在内置演员上播放，不会写入当前工程。拨杆动作映射到左上臂。" :
                    "开关只影响试听。补录只启动该轨的输入，完整录一遍，其余轨保留。写入后可在动作库编辑各轨关键帧，全部写入可一步撤销。")
        }
        Section {
            if m.standalone {
                Button("绑定到当前角色…") { m.reset(keepingPacket:true) }
                    .accessibilityIdentifier("cast.toProject")
            }
            Button("导出合演包…") {
                do {
                    document = try LiveCastDocument(draft)
                    saving = true
                } catch { m.message = error.localizedDescription }
            }
            .accessibilityIdentifier("cast.export")
            Button(m.standalone ? "退出独立播放" : "放弃并重试", role: .destructive) { m.reset() }
                .accessibilityIdentifier("cast.discard")
        } footer: {
            Text("合演包含全部角色的表演曲线，即使已关闭试听。分享前请取得同意。不含原画、工程名称、相机帧或录音。")
        }
    }
}

private struct CastTouch: View {
    let index: Int
    let route: FacePerformance.Route
    @Binding var signal: FacePerformance.Signal
    var body: some View {
        Section("角色 \(index+1) · 触控") {
            if route.head != nil { axis("歪头", $signal.roll, -65...65) }
            if route.eyes != nil {
                if route.gaze {
                    axis("左右", $signal.horizontal, -1...1)
                    axis("上下", $signal.vertical, -1...1)
                }
                flag("眨眼", $signal.blink)
            }
            if route.mouth != nil || route.dial != nil { axis("张嘴", $signal.jaw, 0...1) }
            if route.mouth != nil { flag("微笑", $signal.smile) }
        }
    }
    private func axis(_ title: String, _ binding: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack { Text(title); Slider(value: binding, in: range).accessibilityLabel(title) }
    }
    private func flag(_ title: String, _ binding: Binding<Double>) -> some View {
        Toggle(title, isOn: Binding(get: { binding.wrappedValue > 0.5 }, set: { binding.wrappedValue = $0 ? 1 : 0 }))
    }
}

private struct CastBindings: View {
    let project: Project
    let index: Int
    let importing: Bool
    @Binding var route: FacePerformance.Route
    private var allowHead: Bool { importing || route.source != .microphone }

    var body: some View {
        Section("角色 \(index+1)") {
            if !importing {
                Picker("来源", selection: $route.source) {
                    ForEach(FacePerformance.Source.allCases) { source in Text(source.title).tag(source) }
                }.pickerStyle(.segmented)
                .onChange(of: route.source) { _, mode in
                    if mode == .microphone { route.head = nil; route.eyes = nil }
                }
            }
            if allowHead {
                bone("头骨", $route.head)
                if let head = route.head {
                    Button("按头骨重新匹配眼睛与口型") {
                        let found = LiveCast.suggested(project,head:head,source:route.source)
                        route.mapEyes(project.layer(found.eyes),project:project)
                        route.mapMouth(project.layer(found.mouth),project:project)
                    }
                }
                switchLayer("眼睛", eyes:true)
            }
            switchLayer("口型", eyes:false)
            bone("拨杆控制骨", $route.dial)
            if !route.hasControl {
                Text("请选择至少一个目标。").font(.footnote).foregroundStyle(.secondary)
            }
            if !importing {
                DisclosureGroup("响应与幅度") {
                    numeric("灵敏度", $route.gain, 0.25...3)
                    numeric("平滑秒数", $route.smoothing, 0...0.3)
                    if route.eyes != nil { Toggle("视线平移", isOn:$route.gaze) }
                    if allowHead { Toggle("左右镜像", isOn:$route.mirror) }
                    if route.dial != nil {
                        numeric("起始角", $route.dialMin, -360...360)
                        numeric("结束角", $route.dialMax, -360...360)
                    }
                }
            }
            if route.eyes != nil || route.mouth != nil { roles }
        }
    }

    private var roles: some View {
        DisclosureGroup("表情对应稿") {
            if let eye = project.layer(route.eyes) {
                cel("睁眼",eye,$route.eyeOpen)
                cel("闭眼",eye,$route.eyeClosed)
            }
            if let mouth = project.layer(route.mouth) {
                cel("闭嘴",mouth,$route.mouthClosed)
                cel("微张",mouth,$route.mouthSmall)
                cel("张开",mouth,$route.mouthOpen)
                cel("大张",mouth,$route.mouthWide)
                cel("微笑",mouth,$route.mouthSmile)
            }
        }
    }

    private func numeric(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title)
            Slider(value:value,in:range).accessibilityLabel(title)
            Text(String(format:"%.2f",value.wrappedValue)).font(.caption.monospacedDigit())
        }
    }

    private func cel(_ title: String, _ l: Layer, _ binding: Binding<Int>) -> some View {
        Picker(title, selection:binding) {
            ForEach(l.childIDs.indices, id:\.self) { i in
                Text(project.layer(l.childIDs[i])?.name ?? "缺少图层").tag(i)
            }
        }
    }

    private func bone(_ title: String, _ binding: Binding<UUID?>) -> some View {
        Picker(title, selection:binding) {
            Text("无").tag(UUID?.none)
            ForEach(project.bones,id:\.id) { b in
                Text("\(b.name) · \(b.id.uuidString.prefix(4))").tag(Optional(b.id))
            }
        }
    }

    private func switchLayer(_ title: String, eyes: Bool) -> some View {
        let selection = Binding<UUID?>(get:{ eyes ? route.eyes : route.mouth }, set:{ id in
            if eyes { route.mapEyes(project.layer(id), project:project) }
            else { route.mapMouth(project.layer(id), project:project) }
        })
        let available = project.layers.filter { $0.kind == .switchLayer && !CelExposure.isTrack($0) && $0.childIDs.count > 1 }
        return Picker(title,selection:selection) {
            Text("无").tag(UUID?.none)
            ForEach(available,id:\.id) { l in
                Text("\(l.name) · \(l.id.uuidString.prefix(4))").tag(Optional(l.id))
            }
        }
    }
}
