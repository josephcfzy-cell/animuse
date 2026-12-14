import SwiftUI

struct PerspectiveTurnSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let groupID: UUID
    @State private var source: UUID?
    @State private var target: UUID?
    @State private var first: Int
    @State private var last: Int
    @State private var angle = 90.0
    @State private var left = false
    @State private var crossing = 0.5
    @State private var allowOcclusion = false
    @State private var followMotion = false
    @State private var job: Task<Void,Never>?
    @State private var errorMessage = ""

    init(project: Project, group: RigSet, time: Double) {
        groupID = group.id
        let ids = group.rootIDs.filter { project.bone($0)?.tags.contains("turn:bridge") == false }
        let active = group.activeRoot(at: time)
        let start = ids.contains(active) ? active : ids.first
        _source = State(initialValue: start)
        _target = State(initialValue: ids.first(where: { $0 != start }))
        let fps = min(240, max(1, project.frameRate))
        let limit = Int(min(999_999, max(0, project.duration)) * fps + 1e-8)
        let at = min(max(0, limit - 2), Int((max(0, min(999_999, time)) * Double(fps)).rounded()))
        _first = State(initialValue: at)
        _last = State(initialValue: min(limit, at + max(2, Int((fps / 2).rounded()))))
    }

    private var members: [Bone] {
        let group = vm.project.rigSetList.first { $0.id == groupID }
        return (group?.rootIDs ?? []).compactMap { vm.project.bone($0) }
            .filter { !$0.tags.contains("turn:bridge") }
    }

    private var fps: Double { min(240, max(1, vm.project.frameRate)) }
    private var limit: Int { Int(min(999_999, max(0, vm.project.duration)) * fps + 1e-8) }
    private var valid: Bool {
        source != nil && target != nil && source != target && (2...240).contains(last - first) && last <= limit
    }

    var body: some View {
        Form {
            Section {
                Picker("起始造型", selection: $source) {
                    ForEach(members) { bone in Text(bone.name).tag(Optional(bone.id)) }
                }
                Picker("结束造型", selection: $target) {
                    ForEach(members) { bone in Text(bone.name).tag(Optional(bone.id)) }
                }
                Button {
                    let original = source
                    source = target; target = original; left.toggle()
                } label: { Label("交换起止方向", systemImage: "arrow.left.arrow.right") }
                Toggle("允许只有一侧能看到的部件", isOn: $allowOcclusion)
                    .accessibilityIdentifier("rigTurn.occlusion")
                Toggle("保留动作 · 逐帧采样", isOn: $followMotion)
                    .accessibilityIdentifier("rigTurn.motion")
            } header: {
                Text("配对造型")
            } footer: {
                Text("两套骨架的对应矢量层请用同名，形状顺序保持一致。启用单侧部件后，没有同名配对的层会在交接点显隐。仍需至少一对同名图层。")
                Text(followMotion ? "每帧同时求两套原稿的动作。请先对齐走位和动作节奏，嵌套表情的对应层也需同名。"
                     : "只在起点和终点取姿势。走动中回头或眨眼时，打开「保留动作」。")
            }
            .disabled(job != nil)
            Section {
                Stepper("起点 · 第 \(first) 帧", value: $first, in: 0...max(0, limit - 2))
                    .onChange(of: first) { old, value in
                        last = min(limit, value + max(2, min(240, last - old)))
                    }
                Stepper("终点 · 第 \(last) 帧", value: $last,
                        in: (first + 2)...max(first + 2, min(first + 240, limit)))
                Picker("透视方向", selection: $left) {
                    Text("向左").tag(true)
                    Text("向右").tag(false)
                }
                .pickerStyle(.segmented)
                HStack {
                    Text("转角")
                    Slider(value: $angle, in: 5...150, step: 5)
                    Text("\(Int(angle))°").monospacedDigit()
                }
                HStack {
                    Text("遮挡交接")
                    Slider(value: $crossing, in: 0.05...0.95, step: 0.05)
                    Text("\(Int((crossing * 100).rounded()))%").monospacedDigit()
                }
            } header: {
                Text("转角与遮挡")
            } footer: {
                Text("逐帧生成可编辑的部件骨骼与贝塞尔节点。层序、显隐或画风不同时，用切换层在指定时刻交接；不会覆盖区间内已有切换点。")
            }
            .disabled(job != nil)
            Section {
                if job != nil {
                    ProgressView("正在采样转身…")
                    Button("停止生成", role: .cancel) { job?.cancel() }
                        .accessibilityIdentifier("rigTurn.cancel")
                } else {
                    Button(action: create) {
                        Label("生成透视转身 · \(max(0, last - first)) 帧", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(!valid)
                    .accessibilityIdentifier("rigTurn.bake")
                }
            } footer: {
                Text("保留两套原稿，新增一个中间角度。生成后定位到中间帧。原稿后续修改不会自动重算。")
            }
        }
        .navigationTitle("透视转身")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { job?.cancel() }
        .alert("无法生成转身", isPresented: Binding(get: { !errorMessage.isEmpty },
                                                set: { if !$0 { errorMessage = "" } })) {
            Button("好", role: .cancel) {}
        } message: { Text(errorMessage) }
    }

    private var request: PerspectiveTurnRequest? {
        guard let source, let target, valid else { return nil }
        let clock = vm.project.frameClock
        return PerspectiveTurnRequest(from: source, to: target, start: clock.seconds(first), end: clock.seconds(last),
            degrees: left ? -angle : angle, crossing: crossing, allowOcclusion: allowOcclusion, followMotion: followMotion)
    }

    @MainActor private func create() {
        guard let input = request, job == nil else { return }
        let project = vm.project, epoch = vm.documentEpoch, revision = vm.revision
        job = Task { @MainActor in
            defer { job = nil }
            let work = Task.detached(priority: .userInitiated) {
                try PerspectiveTurnReview(project: project, request: input)
            }
            do {
                let result = try await withTaskCancellationHandler(operation: { try await work.value },
                                                                    onCancel: { work.cancel() })
                guard !Task.isCancelled else { return }
                guard let current = request, vm.documentEpoch == epoch, vm.revision == revision else {
                    throw PerspectiveTurnReview.Stale()
                }
                try vm.commitPerspectiveTurn(result, matching: current)
                dismiss()
            } catch { if !Task.isCancelled { errorMessage = error.localizedDescription } }
        }
    }
}
