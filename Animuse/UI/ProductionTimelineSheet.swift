import SwiftUI

/// No export side effects. Extending the timeline and changing recovery policy
/// share one undo point. All time navigation uses the current saved frame rate.
@MainActor
struct ProductionTimelineSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var length: String
    @State private var position: String
    @State private var segmented: Bool
    @State private var seconds: Int
    @State private var issue: String?
    @State private var showMaster = false
    private let initial: Project
    private let count: Int

    init(project: Project, time: Double) {
        initial = project
        let n = max(1,Int(exactly:ceil(project.duration * project.frameRate-1e-6)) ?? 1)
        count = n
        _length = State(initialValue:String(n))
        let frame = min(n-1, max(0,Int(exactly:(time * project.frameRate).rounded()) ?? 0))
        _position = State(initialValue:String(frame))
        _segmented = State(initialValue:project.renderCheckpointSeconds != nil)
        _seconds = State(initialValue:project.renderCheckpointSeconds ?? 30)
    }

    private func stamp(_ frame: Int) -> String {
        initial.frameClock.timecode(frame)
    }

    private func draft() throws -> Project {
        guard let n = Int(length), n >= count else { throw ProjectFile.ReadError.invalidCanvas }
        var p = initial
        if n > count { try p.extendProduction(frames:n) }
        try p.setRenderCheckpoint(seconds: segmented ? seconds : nil)
        return p
    }

    private func jump(_ frame: Int) {
        guard vm.project == initial, (0..<count).contains(frame) else { issue = "请重新打开面板，选择已有时间线中的帧。"; return }
        vm.pause()
        vm.scrub(to:initial.frameClock.seconds(frame))
        dismiss()
    }

    private func commit() {
        guard vm.project == initial else { issue = "工程已变化，请重新打开面板。"; return }
        do {
            let p = try draft()
            if p != initial { vm.mutate(label:"长镜头与分段",coalesce:0) { $0 = p } }
            dismiss()
        } catch {
            issue = initial.audioArrangement?.clips.isEmpty == false && Int(length) != count
                ? "已有时长绑定的混音编排。请保留原时长，将后续镜头作为独立工程合片。"
                : "只能延长，至多 60 分钟，工程帧率须在 1–120 fps 之间。"
        }
    }

    private func lengthChoices(rate: Double) -> [Int] {
        let current = Int(length)
        let minutes = [1,3,5,10,20,30,60]
        return minutes.filter { minute in
            let frames = Int(Double(minute*60) * rate)
            return frames >= count && frames != current
        }
    }

    @ViewBuilder private var durationOptions: some View {
        Section("延长镜头 · 不折叠或移动现有关键帧") {
            HStack {
                Text("总帧数")
                TextField("总帧数",text:$length).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("production.length")
            }
            Picker("快速设定",selection:Binding(get:{Int(length) ?? 0},set:{length=String($0)})) {
                let f = min(Double(FrameClock.editingRates.upperBound),max(1,initial.frameRate))
                Text("自定义 / 当前").tag(Int(length) ?? 0)
                ForEach(lengthChoices(rate: f), id: \.self) { m in
                    Text("\(m) 分钟").tag(Int(Double(m * 60) * f))
                }
            }
        }
    }

    @ViewBuilder private var segmentOptions: some View {
        Section {
            Toggle("保存分段渲染配方",isOn:$segmented).accessibilityIdentifier("production.segment")
            if segmented {
                Stepper("每 \(seconds) 秒",value:$seconds,in:1...600)
                Slider(value:Binding(get:{Double(seconds)}, set:{seconds=Int($0.rounded())}),in:1...600,step:1)
            }
            if let p = try? draft() { Text(p.renderCheckpointSummary).font(.footnote) }
        } header: { Text("渲染队列") } footer: {
            Text("保存工程后，在渲染队列中选择「按工程设定」。分段只缓存画面，使用原主音轨，可能增加临时空间。")
        }
    }

    @ViewBuilder private var timelineForm: some View {
        Form {
            Section {
                Button { showMaster = true } label: {
                    Label("母时间轴与跨镜混音",systemImage:"film.stack")
                }
                .accessibilityIdentifier("production.master")
                .disabled((try? draft()) != initial || vm.project != initial)
            } footer: {
                Text("编排本工程与选入的镜头包。若已修改本页设置，请先应用再打开。")
            }
            Section("当前时间线 · \(initial.frameClock.label) fps") {
                HStack {
                    TextField("帧号",text:$position).keyboardType(.numberPad)
                        .accessibilityIdentifier("production.frame")
                    Button("跳转") { jump(Int(position) ?? -1) }
                        .disabled(!(0..<count).contains(Int(position) ?? -1))
                }
                Text("已有 0–\(count-1) 帧 · 末帧 " + stamp(count-1)).font(.footnote.monospacedDigit())
                if !initial.isIntegerFrameRate {
                    Text(initial.fps == 24 ? "非丢帧时码 NDF" : "丢帧时码 DF（仅跳过编号，不删画面）")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("跳转仅定位，不保存面板改动。").font(.caption).foregroundStyle(.secondary)
            }
            durationOptions
            segmentOptions
            if let issue { Text(issue).foregroundStyle(.red) }
            if !initial.markersList.isEmpty {
                Section("镜头标记 · 点按定位") {
                    ForEach(initial.sortedMarkers) { marker in
                        let frame = Int(exactly:(marker.time * initial.frameRate).rounded()) ?? -1
                        if (0..<count).contains(frame) {
                            Button(marker.name + " · " + stamp(frame)) { jump(frame) }
                        }
                    }
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            timelineForm
            .sheet(isPresented:$showMaster,onDismiss:{
                if vm.project.filmMaster != initial.filmMaster { dismiss() }
            }) {
                FilmMasterSheet(project:vm.project,epoch:vm.documentEpoch,revision:vm.revision)
                    .environmentObject(vm)
            }
            .navigationTitle("长镜头与分段").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("应用") { commit() }.accessibilityIdentifier("production.apply") }
            }
        }
    }
}
