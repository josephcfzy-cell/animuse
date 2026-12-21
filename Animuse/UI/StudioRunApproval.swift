import SwiftUI

/// One review and one action: never send the user through a second queue
/// editor or file picker. Only the user can share a completed local movie.
@MainActor
struct StudioRunApproval: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.scenePhase) private var phase
    @ObservedObject var approval: StudioRun.Approval
    let handoff: StudioHandoff
    @State private var task: Task<Void,Never>?

    private var review: StudioRun.Review { approval.review }
    private var valid: Bool {
        handoff.matches(epoch:vm.documentEpoch,revision:vm.revision) && vm.pendingStudioHandoff?.id == handoff.id
    }
    private var dismissTitle: String {
        switch approval.state {
        case .rendering: return "停止并关闭"
        case .checking, .ready: return "取消"
        case .finished: return "完成"
        }
    }
    private func close() {
        task?.cancel()
        vm.finishStudioHandoff(handoff,confirm:false)
    }

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                switch approval.state {
                case .ready:
                    Text(verbatim:review.details)
                        .font(.subheadline).foregroundStyle(.secondary)
                    ForEach(review.entries.indices,id:\.self) { i in
                        Text(verbatim:review.entries[i])
                            .font(.body.monospacedDigit())
                            .fixedSize(horizontal:false,vertical:true)
                    }
                    if !valid { Text("工程已更改，请取消后再发起。").foregroundStyle(.red) }
                    Button {
                        guard task == nil, valid, phase == .active else { return }
                        task = Task { @MainActor in await vm.approveStudioRun(handoff) }
                    } label: {
                        Text(review.batch == nil ? (review.sources.isEmpty ? "确认解除关联" : "确认读取并更新") : "确认并开始渲染")
                            .frame(maxWidth:.infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("studioRun.confirm")
                    .disabled(task != nil || phase != .active || vm.chatBusy || vm.isPlanning || !valid)
                case .checking:
                    ProgressView(review.batch == nil ? "正在核对来源和更新引用…" : "正在核对来源…")
                case .rendering:
                    if let plan = review.batch {
                        StudioRunProgress(queue:approval.queue,indices:plan.indices,showFiles:false)
                    }
                case .finished(let message,let failed):
                    Text(verbatim:message).font(.headline)
                        .foregroundStyle(failed ? Color.orange : Color.primary)
                        .accessibilityIdentifier("studioRun.summary")
                    if let plan = review.batch, approval.didStartQueue {
                        StudioRunProgress(queue:approval.queue,indices:plan.indices,showFiles:true)
                    }
                }
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding()
        }
        .navigationTitle(review.title)
        .toolbar {
            ToolbarItem(placement:.cancellationAction) {
                Button(dismissTitle) { close() }.accessibilityIdentifier("studioRun.close")
            }
        }
        .onChange(of:phase) { _, state in
            if state == .background, approval.state == .rendering || approval.state == .checking { close() }
        }
        .onDisappear {
            task?.cancel()
            if approval.state == .rendering || approval.state == .checking { approval.cancel() }
        }
    }
}

@MainActor
private struct StudioRunProgress: View {
    @ObservedObject var queue: BatchRenderQueue
    let indices: [Int]
    let showFiles: Bool

    var body: some View {
        if let warning = queue.checkpointWarning {
            Text(verbatim:warning).foregroundStyle(.orange)
        }
        if queue.checkingGrid {
            ProgressView("合片预检：正在核对各段尺寸、帧率与声音…")
        }
        ForEach(indices,id:\.self) { i in
            if queue.jobs.indices.contains(i) {
                let row = queue.jobs[i]
                VStack(alignment:.leading,spacing:6) {
                    Text(verbatim:"\(i+1). " + row.title).bold()
                    switch row.state {
                    case .pending: Text("等待中")
                    case .rendering:
                        ProgressView(value:row.progress) { Text("正在渲染 \(Int(100*row.progress))%") }
                    case .cancelling: Text("正在停止…")
                    case .cancelled: Text("已取消")
                    case .failed(let reason): Text(verbatim:reason).foregroundStyle(.red)
                    case .completed(let movie):
                        Text("\(movie.spec.width) × \(movie.spec.height) · \(movie.spec.frames) 帧 · \(movie.spec.hasAudio ? "有声" : "无声")")
                            .font(.footnote)
                        if showFiles {
                            ShareLink(item:movie.url) { Label("分享 MP4",systemImage:"square.and.arrow.up") }
                                .accessibilityIdentifier("studioRun.share.\(i)")
                        }
                    }
                }
                .font(.subheadline)
                .accessibilityElement(children:.contain)
                .accessibilityIdentifier("studioRun.job.\(i)")
            }
        }
    }
}
