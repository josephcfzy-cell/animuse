import Combine
import SwiftUI

/// Both the direct editor button and the reviewed AI handoff open *idle*.
/// The second, mode-specific user gesture is the sole authorization boundary.
@MainActor
struct FacePerformanceSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @StateObject private var monitor = PerformanceMonitor()
    @State private var expanded = false
    @State private var videoSource: UUID?
    @State private var showingCast = false
    @State private var castApplied = false
    private let timer = Timer.publish(every: 1.0/60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    preview
                    if !monitor.message.isEmpty {
                        Text(monitor.message).font(.footnote).foregroundStyle(.red)
                    }
                }
                switch monitor.phase {
                case .idle: setup
                case .opening:
                    Section {
                        if let progress = monitor.videoProgress {
                            if progress.1 == 0 { ProgressView("正在检查本机视频…") }
                            else { ProgressView("已分析 \(progress.0) / \(progress.1) 张",value:Double(progress.0),total:Double(progress.1)) }
                            Button("停止分析") { monitor.discard() }
                        } else {
                            ProgressView("等待设备授权…")
                            Button("取消启动") { monitor.discard() }
                        }
                    }
                case .live, .recording: performance
                case .review: review
                case .stale: EmptyView()
                }
            }
            .navigationTitle("实时表演")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { monitor.close(); dismiss() }
                        .accessibilityIdentifier("performance.close")
                }
                if monitor.phase == .review {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("写入动作") {
                            if monitor.apply(to: vm) { dismiss() }
                        }
                        .accessibilityIdentifier("performance.apply")
                    }
                }
            }
        }
        .sheet(isPresented: $showingCast, onDismiss: {
            if castApplied { dismiss() }
        }) {
            LiveCastSheet(onCommit: { castApplied = true }).environmentObject(vm)
        }
        .onAppear { monitor.bind(vm) }
        .onReceive(timer) { _ in if scene == .active { monitor.tick() } }
        .onChange(of: scene) { _, phase in
            if phase != .active { monitor.interrupt(background: phase == .background) }
        }
        .onChange(of: vm.revision) { _, _ in monitor.invalidate(vm) }
        .onChange(of: vm.documentEpoch) { _, _ in monitor.invalidate(vm) }
        .onDisappear { monitor.close() }
    }

    private var preview: some View {
        ZStack {
            Checkerboard()
            if let image = monitor.image {
                Image(uiImage: image).resizable().scaledToFit()
                    .accessibilityLabel("角色预览")
                    .accessibilityIdentifier("performance.image")
            } else if monitor.previewFailed {
                Text("无法渲染当前画面。请检查素材与图形设备。")
                    .font(.footnote).padding(10).background(.regularMaterial)
            } else if monitor.phase != .stale { ProgressView() }
        }
        .frame(height: 164)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .listRowInsets(EdgeInsets())
    }

    @ViewBuilder private var setup: some View {
        Section {
            Picker("输入", selection: Binding(get: { monitor.route.source }, set: { monitor.select($0) })) {
                ForEach(FacePerformance.Source.allCases) { item in Text(item.title).tag(item) }
            }.pickerStyle(.segmented)
            TextField("新动作名称", text: $monitor.name).accessibilityIdentifier("performance.name")
            if !monitor.route.hasControl {
                Label("请在下方绑定至少一根骨骼或一个切换层。", systemImage: "link")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            HStack {
                Button(enableTitle) { monitor.startInput() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!monitor.route.hasControl || !supported)
                    .accessibilityIdentifier("performance.start")
                Spacer()
                Button("模拟 2 秒") { monitor.demo() }
                    .buttonStyle(.bordered)
                    .disabled(!monitor.route.hasControl)
                    .accessibilityIdentifier("performance.demo")
            }
            Text(guide).font(.footnote).foregroundStyle(.secondary)
        } footer: {
            Text("仅在点按启动后使用所选输入。模拟不访问设备。表演只在本机生成可编辑动作，不保存或上传相机画面、声音或面部网格。")
        }
        if monitor.route.source == .face || monitor.route.source == .touch {
            videoSection
        }
        Section {
            Button { showingCast = true } label: {
                Label("多人合演 · 分轨录制与回放", systemImage: "person.2.fill")
            }
            .accessibilityIdentifier("performance.cast")
        }
        bindings
        profileControls
        Section("响应") {
            control("灵敏度", value: $monitor.route.gain, range: 0.25...3)
            control("平滑（秒）", value: $monitor.route.smoothing, range: 0...0.3)
            if monitor.route.source != .microphone { Toggle("左右镜像", isOn: $monitor.route.mirror) }
        }
    }

    private var videoSection: some View {
        let sources = monitor.base.layers.filter(MotionTracking.isSequence)
        return Section {
            if sources.isEmpty {
                Text("请在对话中添加单人正面视频或图片序列。").font(.footnote)
            } else {
                Picker("已导入的参考层",selection:$videoSource) {
                    Text("请选择").tag(UUID?.none)
                    ForEach(sources) { layer in
                        Text(layer.name).tag(Optional(layer.id))
                    }
                }.accessibilityIdentifier("performance.videoSource")
                Button("本机分析并预演") {
                    if let source = videoSource { monitor.analyzeVideo(source) }
                }.disabled(videoSource == nil || !monitor.route.hasControl)
                 .accessibilityIdentifier("performance.videoAnalyze")
            }
        } header: { Text("视频转表演") } footer: {
            Text("使用下方头、眼、口与拨杆绑定。首帧自然睁眼闭嘴，单人连续 3–180 张，最长 30 秒。不会使用摄像头或麦克风，不向模型发送画面；若参考遮住角色，分析前请隐藏参考层。")
        }
    }

    private var supported: Bool {
        monitor.route.source != .face || PerformanceInputs.canTrackFace
    }

    private var enableTitle: String {
        switch monitor.route.source {
        case .face: return "启动前置相机"
        case .microphone: return "启动麦克风"
        case .pad: return "连接手柄"
        case .touch: return "启动触控"
        }
    }

    private var guide: String {
        switch monitor.route.source {
        case .face:
            return supported ? "正视前置相机，保持自然表情，校准后录制。支持歪头、眼神、眨眼、张嘴与微笑。" :
                "本机不支持 ARKit 面部追踪，请选择触控或模拟。"
        case .microphone: return "只读取实时音量，驱动口型切换或旋转控制骨。若要保存声音，请使用配音录制。"
        case .pad: return "请先连接扩展手柄。左杆控制视线、右杆控制歪头、右扳机张嘴；A 眨眼、B 微笑。可另外选择控制骨输入轴和动作按键。"
        case .touch: return "拖动滑杆和切换开关来表演。可在没有摄像头或手柄的设备上使用。"
        }
    }

    @ViewBuilder private var bindings: some View {
        Section("绑定 · 起点 \(String(format: "%.2f", monitor.start)) 秒") {
            if monitor.route.source != .microphone {
                bonePicker("歪头", selection: $monitor.route.head)
                switchPicker("眼睛", eyes: true)
            }
            switchPicker("口型", eyes: false)
            bonePicker(monitor.route.source == .pad ? "手柄 → 控制骨" : "张口或音量 → 骨骼", selection: $monitor.route.dial)
            if monitor.route.dial != nil {
                control("起始角", value: $monitor.route.dialMin, range: -360...360)
                control("结束角", value: $monitor.route.dialMax, range: -360...360)
                Text("绑定智能骨的驱动骨后，动作会通过该骨控制已有映射。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if monitor.route.source == .touch || monitor.route.source == .pad {
                Picker("按键动作", selection: $monitor.route.button) {
                    Text("无").tag(UUID?.none)
                    ForEach(monitor.base.actionList, id: \.id) { item in Text(item.name).tag(Optional(item.id)) }
                }
                .pickerStyle(.menu)
            }
            if monitor.route.eyes != nil || monitor.route.mouth != nil {
                DisclosureGroup("表情对应稿", isExpanded: $expanded) {
                    if let eyes = monitor.base.layer(monitor.route.eyes) {
                        Toggle("视线平移", isOn: $monitor.route.gaze)
                        cel("睁眼", eyes, $monitor.route.eyeOpen)
                        cel("闭眼", eyes, $monitor.route.eyeClosed)
                    }
                    if let mouth = monitor.base.layer(monitor.route.mouth) {
                        cel("闭嘴", mouth, $monitor.route.mouthClosed)
                        cel("微张", mouth, $monitor.route.mouthSmall)
                        cel("张开", mouth, $monitor.route.mouthOpen)
                        cel("大张", mouth, $monitor.route.mouthWide)
                        cel("微笑", mouth, $monitor.route.mouthSmile)
                    }
                }
            }
        }
    }

    @ViewBuilder private var profileControls: some View {
        let mic = monitor.route.source == .microphone
        if mic || monitor.route.source == .pad {
            let saved = mic ? monitor.base.microphoneDial : monitor.base.controllerDial
            Section {
                if mic {
                    control("音量门限（dBFS）", value: Binding(get:{ monitor.route.microphoneGate }, set:{ v in
                        monitor.route.dialInput = .level; monitor.route.threshold = v
                    }), range: -90 ... -15)
                } else {
                    Picker("控制骨输入", selection: Binding(get:{ monitor.route.dialInput ?? .rightTrigger },
                        set:{ monitor.route.dialInput = $0 })) {
                        ForEach(AudioArrangement.Dial.Input.allCases.filter { $0 != .level },id: \.self) { input in
                            Text(input.title).tag(input)
                        }
                    }.accessibilityIdentifier("performance.axis")
                    control("输入死区",value:$monitor.route.threshold,range:0...0.5)
                    Picker("动作按键", selection: $monitor.route.buttonSource) {
                        ForEach(AudioArrangement.Dial.Button.allCases,id: \.self) { button in
                            Text(button.rawValue).tag(button)
                        }
                    }
                    Text("若用 A 或 B 触发动作，也会同时执行已绑定的表情。摇杆中心对应起止角的中点。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("保存控制骨映射并关闭") {
                    if monitor.persistDial(in:vm,remove:false) { dismiss() }
                }.disabled(monitor.route.dial == nil).accessibilityIdentifier("performance.saveDial")
                if saved != nil {
                    Button("移除此输入的映射",role:.destructive) {
                        if monitor.persistDial(in:vm,remove:true) { dismiss() }
                    }
                }
            } header: { Text(saved == nil ? "控制骨映射" : "工程已存映射 · 可编辑") }
              footer: { Text("只保存单人控制骨、输入设置和按键动作，不含头、眼、口、镜像或设备授权。切换到该输入时加载。") }
        }
    }

    private func bonePicker(_ title: String, selection: Binding<UUID?>) -> some View {
        Picker(title, selection: selection) {
            Text("无").tag(UUID?.none)
            ForEach(monitor.base.bones, id: \.id) { item in
                Text("\(item.name) · \(item.id.uuidString.prefix(4))").tag(Optional(item.id))
            }
        }.pickerStyle(.menu)
    }

    private func switchPicker(_ title: String, eyes: Bool) -> some View {
        let selection = Binding<UUID?>(get: { eyes ? monitor.route.eyes : monitor.route.mouth }, set: { id in
            let p = monitor.base
            if eyes { monitor.route.mapEyes(p.layer(id), project: p) }
            else { monitor.route.mapMouth(p.layer(id), project: p) }
        })
        let layers = monitor.base.layers.filter {
            $0.kind == .switchLayer && $0.childIDs.count >= 2 && !CelExposure.isTrack($0)
        }
        return Picker(title, selection: selection) {
            Text("无").tag(UUID?.none)
            ForEach(layers, id: \.id) { item in
                Text("\(item.name) · \(item.id.uuidString.prefix(4))").tag(Optional(item.id))
            }
        }.pickerStyle(.menu)
    }

    private func cel(_ title: String, _ layer: Layer, _ index: Binding<Int>) -> some View {
        Picker(title, selection: index) {
            ForEach(layer.childIDs.indices, id: \.self) { i in
                Text("\(i + 1) · \(monitor.base.layer(layer.childIDs[i])?.name ?? "缺少图层")").tag(i)
            }
        }.pickerStyle(.menu)
    }

    @ViewBuilder private var performance: some View {
        Section {
            HStack {
                Label(monitor.receiving ? "信号正常" : "等待信号", systemImage: "waveform")
                ProgressView(value: monitor.level).frame(maxWidth: 120)
                Spacer()
                Text(String(format: "%.1f / 30 秒", monitor.elapsed)).font(.caption.monospacedDigit())
            }
            if monitor.phase == .live {
                if monitor.route.source != .microphone {
                    Button(monitor.calibrated ? "重新校准" : "校准中性表情") { monitor.calibrate() }
                        .disabled(!monitor.receiving)
                        .accessibilityIdentifier("performance.calibrate")
                }
                Button("开始录制动作") { monitor.begin() }
                    .disabled(!monitor.receiving || (monitor.route.source == .face && !monitor.calibrated))
                    .accessibilityIdentifier("performance.record")
            } else {
                Button("停止并预览") { monitor.finish() }
                    .disabled(monitor.elapsed < 0.1).accessibilityIdentifier("performance.stop")
            }
            Button("停止输入并放弃", role: .destructive) { monitor.discard() }
                .accessibilityIdentifier("performance.discard")
        } footer: { Text(guide) }
        if monitor.route.source == .touch {
            Section("实时控制") {
                if monitor.route.head != nil { control("歪头", value: $monitor.touch.roll, range: -65...65) }
                if monitor.route.eyes != nil {
                    if monitor.route.gaze {
                        control("左右", value: $monitor.touch.horizontal, range: -1...1)
                        control("上下", value: $monitor.touch.vertical, range: -1...1)
                    }
                    toggle("眨眼", $monitor.touch.blink)
                }
                if monitor.route.dial != nil || monitor.route.mouth != nil {
                    control("张嘴", value: $monitor.touch.jaw, range: 0...1)
                }
                if monitor.route.mouth != nil { toggle("微笑", $monitor.touch.smile) }
                if monitor.route.button != nil { Toggle("触发动作（每次打开）", isOn: $monitor.touch.trigger) }
            }
        }
    }

    @ViewBuilder private var review: some View {
        if let draft = monitor.draft {
            Section(monitor.reviewedVideo ? "视频表演 · 本机分析" : (monitor.synthetic ? "模拟校准 · 未使用设备" : "表演预览 · 输入已停止")) {
                Text(monitor.name).font(.headline)
                Slider(value: Binding(get: { monitor.reviewTime }, set: { monitor.seek(to: $0) }), in: 0...draft.duration)
                    .accessibilityLabel("表演时间")
                Text(String(format: "%.2f / %.2f 秒", monitor.reviewTime, draft.duration))
                    .font(.caption.monospacedDigit())
                Text("\(draft.frames) 帧 · \(draft.keyCount) 个关键帧 · \(draft.triggers) 次动作触发")
                    .accessibilityIdentifier("performance.stats")
                Text("写入后会新增动作和时间线引用，可在动作库编辑源或移动引用。原有关键帧保留，重叠时以新引用为准。可一步撤销。")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("放弃并重试", role: .destructive) { monitor.discard() }
                    .accessibilityIdentifier("performance.discard")
            }
        }
    }

    private func control(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(label).font(.subheadline)
            Slider(value: value, in: range).accessibilityLabel(label)
            Text(String(format: "%.2f", value.wrappedValue)).font(.caption.monospacedDigit())
        }
    }

    private func toggle(_ label: String, _ value: Binding<Double>) -> some View {
        Toggle(label, isOn: Binding(get: { value.wrappedValue > 0.5 }, set: { value.wrappedValue = $0 ? 1 : 0 }))
    }
}
