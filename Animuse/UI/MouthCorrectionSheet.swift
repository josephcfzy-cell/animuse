import SwiftUI
import AVFoundation

/// Author corrections directly on the selected switch. Analysing, auditioning
/// and selecting a range leave both the document and the source audio intact.
@MainActor
struct MouthCorrectionSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var epoch = UUID()
    @State private var revision = -1
    @State private var target: UUID?
    @State private var start = 0
    @State private var length = 1
    @State private var mode = MouthCorrection.Mode.variant
    @State private var shape = 0
    @State private var text = ""
    @State private var shift = 1
    @State private var slots = [0, 1, 2, 3]
    @State private var fit = false
    @State private var gate = -42.0
    @State private var rms: [Double] = []
    @State private var reading = false
    @State private var warning: String?
    @State private var player: AVAudioPlayer?
    @State private var timer: Task<Void, Never>?

    private var clock: FrameClock { vm.project.frameClock }
    private var total: Int { MouthCorrection.totalFrames(vm.project) }
    private var choices: [Layer] { vm.project.layers.filter(MouthCorrection.isCandidate) }
    private var selected: Layer? { vm.project.layer(target) }
    private var names: [String] { selected?.childIDs.map { vm.project.layer($0)?.name ?? "缺失" } ?? [] }
    private var lastStart: Int { max(0, total - 1) }
    private var maxLength: Int { min(MouthCorrection.limit, max(1, total - start)) }
    private var busy: Bool {
        vm.isRecording || vm.speechTask != nil || vm.filmInstallationInProgress || vm.chatBusy || vm.isPlanning
    }
    private var isSpeech: Bool { mode == .pinyin || mode == .english }
    private var needsAudio: Bool { mode == .levels || (isSpeech && fit) }
    private var positions: [Int] {
        guard let track = selected?.anim.switchIndex else { return [] }
        return [0] + track.keys.compactMap { key in
            guard let f = Int(exactly: ceil(key.time * clock.rate - 1e-8)), f > 0, f < total else { return nil }
            return f
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if choices.isEmpty {
                    Text("请先添加一个有多个口型子图的切换组，或插入带嘴部切换的角色。")
                } else if total == 0 {
                    Text(MouthCorrection.Problem.frames.localizedDescription)
                } else {
                    timeline
                    tools
                    if mode != .variant { mapping }
                    review
                }
                if let warning { Text(warning).font(.footnote).foregroundStyle(.orange) }
            }
            .navigationTitle("口型校正台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
            .onAppear {
                vm.pause()
                epoch = vm.documentEpoch
                revision = vm.revision
                target = choices.first(where: { $0.tags.contains("mouth") })?.id ?? choices.first?.id
                start = min(lastStart, max(0, Int(exactly: (vm.currentTime * clock.rate).rounded()) ?? 0))
                length = min(maxLength, max(1, clock.nominal))
                slots = MouthCorrection.defaultSlots(names)
            }
            .onChange(of: target) { _, _ in
                slots = MouthCorrection.defaultSlots(names)
                shape = 0
            }
            .onChange(of: start) { _, _ in stop(); length = min(length, maxLength) }
            .onChange(of: length) { _, _ in stop() }
            .onChange(of: phase) { _, p in if p != .active { stop() } }
            .onChange(of: vm.documentEpoch) { _, _ in stop(); dismiss() }
            .task { await readWave() }
            .onDisappear { stop() }
        }
    }

    private var timeline: some View {
        Section {
            Picker("角色切换组", selection: $target) {
                ForEach(choices) { layer in
                    Text("\(layer.name) · \(layer.id.uuidString.prefix(6))").tag(Optional(layer.id))
                }
            }
            HStack {
                Text("\(clock.timecode(start)) 至 \(clock.timecode(start + length - 1))")
                    .font(.caption.monospacedDigit())
                Spacer()
                Text("\(clock.display) fps").font(.caption).foregroundStyle(.secondary)
            }
            MouthWaveStrip(rms: rms, total: total, start: $start, length: length)
            if reading { ProgressView("分析主音轨…") }
            Stepper("起点　F\(start)", value: $start, in: 0...lastStart)
                .accessibilityIdentifier("mouth.start")
            Stepper("长度　\(length) 帧", value: $length, in: 1...maxLength)
                .accessibilityIdentifier("mouth.length")
            if maxLength > 1 {
                Slider(value: Binding(get: { Double(min(length, maxLength)) },
                                      set: { length = Int($0.rounded()) }),
                       in: 1...Double(maxLength), step: 1)
                    .accessibilityLabel("选区长度")
            }
            HStack {
                Button("上一段") { selectHold(-1) }
                Button("当前段") { selectHold(0) }
                Button("下一段") { selectHold(1) }
                Spacer()
                Button(player == nil ? "试听" : "停止") { audition() }
                    .disabled(vm.audioURL == nil || busy)
            }
            .buttonStyle(.borderless)
        } footer: {
            Text("轻点或拖动总览定位起点。按原切换键选择一段，最多 \(MouthCorrection.limit) 帧。试听只播放选区。")
        }
    }

    private var tools: some View {
        Section("校正方式") {
            Picker("处理", selection: $mode) {
                ForEach(MouthCorrection.Mode.allCases, id: \.self) { m in Text(m.label).tag(m) }
            }
            .accessibilityIdentifier("mouth.mode")
            if mode == .variant { childPicker("口型", $shape) }
            if isSpeech {
                TextField(mode == .english ? "如 hello" : "如 妈妈 或 ma ma", text: $text)
                    .autocorrectionDisabled()
                Toggle("仅分配到有声帧", isOn: $fit)
                Text("按拼音或英文拼写估算口型；不是声学音素识别。").font(.caption).foregroundStyle(.secondary)
            }
            if mode == .shift {
                let n = max(1, length - 1)
                Stepper("负数提前，正数延后　\(shift) 帧", value: $shift, in: -n...n)
                Text("只移动选区内的口型，空缺闭口；越出选区的部分丢弃。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if needsAudio {
                Text("静音门限　\(Int(gate)) dBFS").font(.footnote.monospacedDigit())
                Slider(value: $gate, in: -80 ... -6, step: 1).accessibilityLabel("静音门限")
                Text("使用已应用的主音轨，配乐和环境声也会触发。建议先用干声校正，再合成配乐。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var mapping: some View {
        Section {
            DisclosureGroup("自定义口型映射") {
                ForEach(0..<4, id: \.self) { i in
                    childPicker(["闭口", "小口", "开口", "大口"][i], $slots[i])
                }
            }
        }
    }
    private func childPicker(_ title: String, _ value: Binding<Int>) -> some View {
        let list = names
        return Picker(title, selection: value) {
            ForEach(list.indices, id: \.self) { n in Text("\(n) · \(list[n])").tag(n) }
        }
    }

    private func command() throws -> MouthCorrection.Command {
        guard vm.documentEpoch == epoch, vm.revision == revision else { throw MouthCorrection.Problem.stale }
        guard let target else { throw MouthCorrection.Problem.target }
        let levels = needsAudio ? try MouthCorrection.energy(rms: rms, startFrame: start, frameCount: length, gateDB: gate) : ""
        let arg: String
        switch mode {
        case .variant: arg = String(shape)
        case .silence: arg = ""
        case .levels: arg = levels
        case .shift: arg = String(shift)
        case .pinyin, .english: arg = text
        }
        var c = MouthCorrection.Command(layerID: target, startFrame: start, frameCount: length, mode: mode, text: arg)
        if mode != .variant { c.slots = slots }
        if isSpeech && fit { c.voiced = levels.map { $0 != "0" } }
        return c
    }

    private var review: some View {
        let result = Result { try MouthCorrection.preview(command(), in: vm.project) }
        return Section {
            switch result {
            case .failure(let error): Text(error.localizedDescription).font(.footnote).foregroundStyle(.secondary)
            case .success(let plan):
                Text("原始　\(describe(plan.original))")
                Text("调整　\(describe(plan.proposed))")
                Button("应用校正 · \(plan.changed) 帧") { apply() }
                    .disabled(plan.changed == 0 || busy)
                    .accessibilityIdentifier("mouth.apply")
            }
        } header: { Text("口型编号 × 持续帧数") } footer: {
            Text("只改所选切换组，区间结束恢复原表演，不改动音频。可以撤销。")
        }
    }

    private func describe(_ values: [Int]) -> String {
        var i = 0, runs = [String]()
        while i < values.count && runs.count < 16 {
            var j = i + 1
            while j < values.count && values[j] == values[i] { j += 1 }
            runs.append("\(values[i])×\(j - i)")
            i = j
        }
        return runs.joined(separator: "  ") + (i < values.count ? " …" : "")
    }

    private func selectHold(_ delta: Int) {
        let marks = positions
        let i = min(marks.count - 1, max(0, (marks.lastIndex(where: { $0 <= start }) ?? 0) + delta))
        start = marks[i]
        let end = marks.first(where: { $0 > start }) ?? total
        length = min(MouthCorrection.limit, max(1, end - start))
    }

    private func apply() {
        guard !busy else { return }
        stop()
        do {
            let count = try vm.correctMouth(command(), epoch: epoch, revision: revision)
            vm.scrub(to: clock.seconds(start))
            vm.showToast("已校正 \(count) 帧口型")
            dismiss()
        } catch { warning = error.localizedDescription }
    }

    private func readWave() async {
        guard let url = vm.audioURL else { return }
        reading = true
        defer { reading = false }
        let rate = clock.rate, duration = vm.project.duration
        let task = Task.detached(priority: .userInitiated) {
            try LipSync.rms(url: url, fps: rate, duration: duration, smoothing: false)
        }
        do {
            let samples = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            if !Task.isCancelled, vm.audioURL == url { rms = samples }
        } catch is CancellationError { return }
        catch { warning = "无法读取波形，仍可手动校正。" }
    }

    private func stop() {
        timer?.cancel()
        timer = nil
        player?.stop()
        player = nil
    }
    private func audition() {
        if player != nil { stop(); return }
        guard let url = vm.audioURL else { return }
        do {
            let audio = try AVAudioPlayer(contentsOf: url)
            let from = clock.seconds(start)
            let seconds = min(audio.duration, min(vm.project.duration, clock.seconds(start + length))) - from
            guard seconds > 0 else { throw MouthCorrection.Problem.missing }
            audio.currentTime = from
            guard audio.play() else { throw MouthCorrection.Problem.missing }
            player = audio
            timer = Task { @MainActor in
                do { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) } catch { return }
                stop()
            }
        } catch { warning = error.localizedDescription }
    }
}

private struct MouthWaveStrip: View {
    let rms: [Double]
    let total: Int
    @Binding var start: Int
    let length: Int

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                let columns = max(1, min(total, Int(size.width)))
                let dx = size.width / CGFloat(columns)
                let peak = max(0.001, rms.max() ?? 0)
                let scale = size.width / CGFloat(max(1, total))
                let selection = CGRect(x: CGFloat(start) * scale, y: 0,
                                       width: max(2, CGFloat(length) * scale), height: size.height)
                context.fill(Path(selection), with: .color(.accentColor.opacity(0.18)))
                for n in 0..<columns {
                    let a = min(rms.count, n * total / columns), b = min(rms.count, (n + 1) * total / columns)
                    let h = max(1, CGFloat((rms[a..<b].max() ?? 0) / peak) * size.height * 0.94)
                    let bar = CGRect(x: CGFloat(n) * dx, y: (size.height - h) / 2, width: max(1, dx - 1), height: h)
                    context.fill(Path(bar), with: .color(.accentColor))
                }
                context.stroke(Path(selection), with: .color(.accentColor), lineWidth: 1)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { e in
                let fraction = max(0, min(1, e.location.x / max(1, proxy.size.width)))
                start = max(0, min(total - 1, Int(fraction * CGFloat(total))))
            })
        }
        .frame(height: 66)
        .accessibilityLabel("主音轨波形")
        .accessibilityValue("起点第 \(start) 帧，\(length) 帧")
    }
}
