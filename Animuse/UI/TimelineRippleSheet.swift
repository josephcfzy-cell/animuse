import SwiftUI

@MainActor
struct TimelineRippleSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var removing = false
    @State private var start: String
    @State private var count = "1"
    @State private var publish = true
    @State private var preview: TimelineRippleProposal?
    @State private var problem: String?
    @State private var work: Task<Void, Never>?
    @FocusState private var entering: Bool

    init(frame: Int) {
        _start = State(initialValue: String(frame))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("波纹模式", selection: $removing) {
                        Text("插入停格").tag(false)
                        Text("删除区间").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("ripple.mode")
                    field("起始帧（从 0 起算）", text: $start, id: "start")
                    field("帧数", text: $count, id: "count")
                    Text(String(format: "%@ fps   ·   原片 %.3f 秒", vm.project.frameClock.label, vm.project.duration))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                } footer: {
                    Text(removing
                         ? "删除起始帧及之后指定帧数，后续内容同步前移。移除区间内的标记和关键帧，在切口保留必要的边界帧。"
                         : "在起始帧之前延长当前画面。跨越切点的音频拆分，中间留白，不改变音调。恰好在切点起始的片段整体后移。")
                }
                Section {
                    Button("预览全片改动") { prepare() }
                        .accessibilityIdentifier("ripple.preview")
                    if let plan = preview {
                        let summary = plan.report
                        Label(String(format: "片长变为 %.3f 秒", summary.duration), systemImage: "film")
                            .font(.headline.monospacedDigit())
                        Text(summary.summary).font(.subheadline).accessibilityIdentifier("ripple.summary")
                        if summary.remix {
                            Toggle("同时重新混音并应用声音", isOn: $publish)
                                .accessibilityIdentifier("ripple.publish")
                            Text(publish
                                 ? "在本机生成新的立体声文件。若混音失败，画面和声音都不会改变。"
                                 : "只修改混音草稿。播放和导出仍使用原音轨，请在混音台重新应用。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                } footer: {
                    Text("影响所有轨道，不限当前筛选。引用、实时修饰和不能安全切分的轨道会阻止整次改动。应用后可以一次撤销。")
                }
            }
            .disabled(work != nil)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("全片波纹编辑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { work?.cancel(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if work != nil { ProgressView() }
                    else {
                        Button(removing ? "确认删除" : "应用") { install() }
                            .disabled(preview == nil)
                            .accessibilityIdentifier("ripple.commit")
                    }
                }
            }
        }
        .interactiveDismissDisabled(work != nil)
        .onChange(of: removing) { _, _ in invalidate() }
        .onChange(of: start) { _, _ in invalidate() }
        .onChange(of: count) { _, _ in invalidate() }
        .onDisappear { work?.cancel() }
        .presentationDetents([.large])
    }

    private func field(_ title: String, text: Binding<String>, id: String) -> some View {
        LabeledContent(title) {
            TextField(title, text: text)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numberPad)
                .focused($entering)
                .monospacedDigit()
                .accessibilityIdentifier("ripple." + id)
        }
    }

    private func invalidate() { preview = nil; problem = nil }

    private func prepare() {
        entering = false
        invalidate()
        do {
            guard let frame = Int(start), let n = Int(count), (1...144000).contains(n)
            else { throw TimelineRipple.Problem.range }
            preview = try vm.previewRipple(atFrame: frame, frames: removing ? -n : n)
        } catch { problem = error.localizedDescription }
    }

    private func install() {
        guard let plan = preview, work == nil else { return }
        let needsAudio = publish && plan.report.remix
        work = Task { @MainActor in
            defer { work = nil }
            var temporary: URL?
            defer { if let temporary { try? FileManager.default.removeItem(at: temporary) } }
            do {
                var master: AudioTrack?
                if needsAudio, let mix = plan.output.audioArrangement {
                    let rendered = try await AudioMixFiles.render(mix, duration: plan.output.duration, preview: false)
                    temporary = rendered.url
                    master = rendered.track
                }
                try Task.checkCancellation()
                try vm.commitRipple(plan, publishedMaster: master)
                temporary = nil
                dismiss()
            } catch is CancellationError {
                return
            } catch { problem = error.localizedDescription }
        }
    }
}
