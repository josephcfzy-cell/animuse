import SwiftUI
import UIKit

struct LiveDraftOfferView: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.supportsMultipleWindows) private var supportsWindows
    @State private var offered = false
    @State private var confirming:LiveReferenceDrafts.Editor?
    @State private var rejected = false

    var body: some View {
        if supportsWindows {
            Section("本机跨窗口预览") {
                Toggle("允许预览本窗口草稿",isOn:Binding(get:{ offered },set:{ on in
                    if on { confirming = vm.draftReferenceEditor }
                    else {
                        vm.offerLiveReferenceDraft(false)
                        offered = false
                    }
                }))
                .accessibilityIdentifier("references.liveDraft.offer")
                Text("仅供同一设备已引用此工程的另一个窗口预览。离开前台、关闭或切换工程后停止共享。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .onAppear { offered = vm.offersLiveReferenceDraft }
            .onReceive(NotificationCenter.default.publisher(for:LiveReferenceDrafts.changed)) { _ in
                offered = vm.offersLiveReferenceDraft
            }
            .onChange(of:vm.documentEpoch) { _, _ in confirming = nil }
            .onChange(of:vm.docID) { _, _ in confirming = nil }
            .alert("允许本机引用窗口预览草稿？",
                   isPresented:Binding(get:{ confirming != nil },set:{ if !$0 { confirming = nil } }),presenting:confirming) { editor in
                Button("仅本窗口启用") {
                    rejected = vm.draftReferenceEditor != editor || !vm.offerLiveReferenceDraft(true)
                    offered = vm.offersLiveReferenceDraft
                }
                Button("取消",role:.cancel) {}
            } message: { _ in
                Text("可能包含未保存的画面。只在此 App 的本机窗口中预览，不交给 AI，不写入对方工程，也不导出。")
            }
            .alert("不能开启草稿预览",isPresented:$rejected) {
                Button("知道了",role:.cancel) {}
            } message: {
                Text("请让此工程只保留一个前台编辑窗口，再重试。")
            }
        }
    }
}

struct LiveDraftReferenceButton: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.supportsMultipleWindows) private var supportsWindows
    let link:LinkedScene
    @State private var preview:LiveReferenceDrafts.Permit?
    @State private var unavailable:String?

    var body: some View {
        if supportsWindows {
            Button("预览另一窗口的草稿") {
                do { preview = try vm.beginLiveReferencePreview(link) }
                catch { unavailable = error.localizedDescription }
            }
            .accessibilityIdentifier("references.liveDraft.preview." + link.id.uuidString)
            .sheet(item:$preview) { permit in
                LiveDraftReferenceSheet(permit:permit)
                    .environmentObject(vm)
            }
            .alert("草稿预览未开启",isPresented:Binding(get:{ unavailable != nil },set:{ if !$0 { unavailable = nil } })) {
                Button("知道了",role:.cancel) {}
            } message: {
                Text(unavailable ?? "")
            }
            .onChange(of:link.sourceID) { _, _ in cancel() }
            .onChange(of:link.sourceLayerID) { _, _ in cancel() }
        }
    }

    private func cancel() {
        if let preview { LiveReferenceDrafts.shared.end(preview) }
        preview = nil
    }
}

private struct LiveDraftReferenceSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let permit:LiveReferenceDrafts.Permit

    @State private var stamp:LiveReferenceDrafts.Stamp?
    @State private var time:Double = 0
    @State private var frame:UIImage?
    @State private var shownRevision:Int?
    @State private var issue:String?
    @State private var painter = ReviewPainter()

    private struct Sample:Hashable {
        let stamp:LiveReferenceDrafts.Stamp?
        let hostRevision:Int
        let time:Double
    }
    private var sample:Sample { .init(stamp:stamp,hostRevision:vm.revision,time:time) }

    var body: some View {
        NavigationStack {
            VStack(alignment:.leading,spacing:14) {
                Label("只预览另一窗口的草稿",systemImage:"eye")
                    .font(.headline)
                Text("画面含来源尚未保存的编辑。不会修改当前工程、时间轴、撤销记录或导出结果。")
                    .font(.footnote).foregroundStyle(.secondary)
                ZStack {
                    Checkerboard()
                    if let frame {
                        Image(uiImage:frame).resizable().scaledToFit()
                            .accessibilityLabel("应用本地覆盖后的实时来源画面")
                    } else if let issue {
                        Text(issue).multilineTextAlignment(.center).padding(12).background(.regularMaterial)
                    } else { ProgressView() }
                }
                .frame(height:280)
                .clipShape(RoundedRectangle(cornerRadius:14))
                .accessibilityIdentifier("references.liveDraft.frame")
                HStack {
                    Slider(value:$time,in:0...max(0.01,vm.project.duration))
                        .accessibilityLabel("草稿预览时间")
                    Text(String(format:"%.2f 秒",time)).monospacedDigit().font(.caption)
                }
                if let shownRevision, let stamp, frame != nil {
                    Text(stamp.revision == shownRevision ? "来源窗口修订 \(shownRevision) · 未应用" :
                            "画面停在修订 \(shownRevision)，正在更新来源")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength:4)
            }.padding()
            .navigationTitle("跨窗口草稿")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
        .onAppear {
            time = min(max(0,vm.currentTime),vm.project.duration)
            syncStamp()
        }
        .onReceive(NotificationCenter.default.publisher(for:LiveReferenceDrafts.changed)) { _ in syncStamp() }
        .onChange(of:vm.documentEpoch) { _, _ in syncStamp() }
        .onChange(of:vm.docID) { _, _ in syncStamp() }
        .onChange(of:vm.revision) { _, _ in
            frame = nil
            time = min(time,vm.project.duration)
            syncStamp()
        }
        .onDisappear {
            LiveReferenceDrafts.shared.end(permit)
            frame = nil
            stamp = nil
            painter = ReviewPainter()
        }
        .task(id:sample) {
            let requested = sample
            guard let version = requested.stamp else { return }
            issue = nil
            // Coalesce consecutive edits/scrubs before doing a Metal render.
            do {
                try await Task.sleep(nanoseconds:110_000_000)
                guard let link = vm.livePreviewLink(permit) else { throw LiveReferenceDrafts.NotReady.mismatch }
                let source = try LiveReferenceDrafts.shared.fetch(permit,expecting:version).project
                let host = vm.project, hostID = permit.host.document
                let merge = Task.detached(priority:.userInitiated) {
                    try Task.checkCancellation()
                    return try LiveDraftReferenceFrame.make(host:host,hostID:hostID,link:link,source:source)
                }
                let snapshot = try await withTaskCancellationHandler(operation:{ try await merge.value },onCancel:{ merge.cancel() })
                guard matches(requested) else { return }
                let bytes = await painter.image(snapshot,at:min(snapshot.duration,requested.time))
                guard matches(requested) else { return }
                frame = bytes.flatMap { UIImage(data:$0) }
                if frame == nil { issue = "不能渲染这个草稿画面。当前工程未改动。" }
            } catch {
                guard matches(requested) else { return }
                frame = nil; shownRevision = nil
                issue = error.localizedDescription
            }
        }
    }

    private func matches(_ requested:Sample) -> Bool {
        !Task.isCancelled && sample == requested && vm.livePreviewLink(permit) != nil &&
            (try? LiveReferenceDrafts.shared.stamp(permit)) == requested.stamp
    }

    private func syncStamp() {
        do {
            guard vm.livePreviewLink(permit) != nil else { throw LiveReferenceDrafts.NotReady.mismatch }
            let current = try LiveReferenceDrafts.shared.stamp(permit)
            if current != stamp { issue = nil; stamp = current }
        } catch {
            frame = nil
            shownRevision = nil
            stamp = nil
            issue = error.localizedDescription
            painter = ReviewPainter()
        }
    }
}
