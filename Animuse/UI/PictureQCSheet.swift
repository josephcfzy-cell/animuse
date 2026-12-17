import SwiftUI
import UIKit

/// Confirmation, cancellation and navigation live here rather than in a
/// model tool. No frame data is persisted in chat, the project or the report.
struct PictureQCSheet: View {
    @EnvironmentObject var vm: AppModel
    let handoff: StudioHandoff
    let request: StudioPictureQC.Request
    @State private var run: UUID?
    @State private var report: PictureQC.Report?
    @State private var selected: PictureQC.Finding?
    @State private var kindFilter: PictureQC.Kind?
    @State private var notice: String?
    @State private var noteDraft: PictureQCNotes.Draft?

    private var valid: Bool {
        vm.pendingStudioHandoff?.id == handoff.id &&
            handoff.matches(epoch:vm.documentEpoch,revision:vm.revision)
    }

    var body: some View {
        List {
            if !valid {
                Text(PictureQC.Problem.stale.localizedDescription).foregroundStyle(.red)
            } else if let report {
                review(report)
            } else if let window = try? request.window(vm.project) {
                confirmation(window)
            } else {
                Text(PictureQC.Problem.range.localizedDescription).foregroundStyle(.red)
            }
            if let notice { Text(verbatim:notice).foregroundStyle(.red) }
            Section("判断边界") {
                Text("逐帧检查离屏画面，长边最多 256 像素。透明、黑白场、停格、闪帧和切点前后变化均为复核线索；淡入淡出、刻意静止或快切也可能被标出。")
                Text("不能判定表演、人物身份、剧情或视线连续性，不检查声音或编码后视频。")
            }.font(.footnote).foregroundStyle(.secondary)
        }
        .navigationTitle("本机像素审片")
        .task(id:run) {
            guard let token = run else { return }
            defer { if run == token { run = nil } }
            do {
                let result = try await vm.confirmPicture(handoff)
                guard !Task.isCancelled, valid, token == run else { return }
                kindFilter = nil
                selected = result.findings.first(where:{ $0.kind != .still }) ?? result.findings.first
                report = result
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled, run == token { notice = error.localizedDescription }
            }
        }
    }

    @ViewBuilder private func confirmation(_ window: PictureQC.Window) -> some View {
        let cuts = window.cuts.sorted().map(String.init).joined(separator:"、")
        Section("范围 · 从 0 开始，含首尾") {
            Text("F\(window.first)–\(window.last)  ·  \(window.length) 帧")
                .font(.headline).monospacedDigit()
            Text("\(window.width)×\(window.height) · \(vm.project.frameClock.display) fps").font(.subheadline)
            Text(request.explicitCuts == nil ? "按编号镜头标记推定切点" : "按指定切点检查")
            Text(verbatim:cuts.isEmpty ? "无切点" : cuts).font(.footnote).monospacedDigit()
            if window.length > 360 {
                Text("长片段将连续检查全部画格，不在批次边界重置闪帧或停格检测；耗时随帧数增加，可随时停止。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Text("只读，不修改工程、不写入文件，不把画面发给模型。")
                .font(.footnote).foregroundStyle(.secondary)
            if run != nil {
                ProgressView("正在渲染并逐帧比对…")
                Button("停止检查",role:.cancel) { run = nil }
                    .accessibilityIdentifier("pictureQC.stop")
            } else {
                Button("确认并检查画面") { notice = nil; run = UUID() }
                    .accessibilityIdentifier("pictureQC.confirm")
                    .buttonStyle(.borderedProminent)
                    .disabled(!valid || vm.renderQueue.isRunning || vm.exportTask != nil || vm.isRecording || vm.baking)
            }
        }
        Section {
            Text("要改变范围，请返回输入「像素审片 0到47帧 切点12,36」。写「无切点」可忽略编号标记。")
                .font(.footnote)
        }
    }

    private func filter(_ kind:PictureQC.Kind?,in result:PictureQC.Report) {
        kindFilter = kind
        let visible = result.filteredFindings(kind)
        if selected.map(visible.contains) != true { selected = visible.first }
    }

    @ViewBuilder private func review(_ result: PictureQC.Report) -> some View {
        Section("画面信号") {
            Text(verbatim:result.summary).font(.headline).monospacedDigit()
                .accessibilityIdentifier("pictureQC.summary")
            if result.findings.isEmpty {
                Text("本段未触发检测阈值。")
            } else {
                let counts = result.countsByKind
                ForEach(PictureQC.Kind.allCases,id:\.self) { kind in
                    if let count = counts[kind],count > 0 {
                        HStack {
                            Text(kind.label)
                            Spacer()
                            Text("\(count) 处").monospacedDigit()
                        }.font(.footnote)
                    }
                }
                Text("点按下列条目，对照相邻画面或跳回编辑器。").font(.footnote)
            }
        }
        Section {
            if !result.findings.isEmpty {
                Menu {
                    Button("全部候选") { filter(nil,in:result) }
                    ForEach(PictureQC.Kind.allCases,id:\.self) { kind in
                        if let count = result.countsByKind[kind],count > 0 {
                            Button("\(kind.label)（\(count)）") { filter(kind,in:result) }
                        }
                    }
                } label: {
                    Label(kindFilter?.label ?? "全部候选",systemImage:"line.3.horizontal.decrease.circle")
                }
                .accessibilityIdentifier("pictureQC.kindFilter")
                Text("当前显示 \(result.filteredFindings(kindFilter).count) / \(result.findings.count) 处")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(result.filteredFindings(kindFilter),id:\.self) { issue in
                VStack(alignment:.leading,spacing:10) {
                    Button {
                        selected = selected == issue ? nil : issue
                    } label: {
                        HStack {
                            Text(verbatim:issue.label).font(.subheadline.weight(.medium)).monospacedDigit()
                            Spacer()
                            Image(systemName:selected == issue ? "chevron.up":"chevron.down")
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("pictureQC.issue.\(issue.kind.rawValue).\(issue.first)")
                    if selected == issue {
                        Text(verbatim:issue.kind.tip).font(.footnote)
                        PictureComparison(project:vm.project,window:result.window,index:issue.first)
                            .id(issue)
                        Button("定位 \(vm.project.frameClock.timecode(issue.first))") {
                            if !vm.locatePicture(issue,ticket:handoff) { notice = PictureQC.Problem.stale.localizedDescription }
                        }
                        .buttonStyle(.bordered).monospacedDigit()
                        .accessibilityIdentifier("pictureQC.seek.\(issue.first)")
                    }
                }
            }
        }
        Section("复核标记") {
            if kindFilter != nil {
                Text("分类筛选仅改变显示；复核标记仍依据整份报告。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let draft=noteDraft {
                PictureNoteRows(draft:draft,clock:vm.project.frameClock)
                Button("确认写入复核标记") {
                    do {
                        try vm.applyPictureNotes(draft,from:handoff)
                        vm.showToast("已添加 \(draft.additions.count) 个复核标记，可一次撤销。")
                    } catch { notice=error.localizedDescription }
                }.buttonStyle(.borderedProminent).accessibilityIdentifier("pictureNotes.confirm.inline")
                Button("取消预览",role:.cancel) { noteDraft=nil }
            } else {
                Button("预览时间轴标记") {
                    do { notice=nil; noteDraft=try vm.preparePictureNotes(from:handoff) }
                    catch { notice=error.localizedDescription }
                }.disabled(result.findings.isEmpty).accessibilityIdentifier("pictureNotes.preview")
            }
        }
        Section("继续对话") {
            Text("「检查审片结果」只在本机读取。用「参考审片指标：」开头提问，才会把本版最多 8 条量化线索提供给当前模型；使用云端时会发送这些指标，不发送图片。修改工程后请重新审片。").font(.footnote)
        }
    }
}

/// Thumbnails are transient local previews, not the source of measurement.
private struct PictureComparison: View {
    let project: Project
    let window: PictureQC.Window
    let index: Int
    @State private var images: [Int:UIImage] = [:]
    @State private var finished = false
    private var range: ClosedRange<Int> { max(window.first,index-1)...min(window.last,index+1) }

    var body: some View {
        HStack(alignment:.top,spacing:6) {
            ForEach(Array(range),id:\.self) { f in
                VStack {
                    ZStack {
                        Color.gray.opacity(0.25)
                        if let image = images[f] { Image(uiImage:image).resizable().scaledToFit() }
                        else if finished { Image(systemName:"exclamationmark.triangle") }
                        else { ProgressView() }
                    }
                    .frame(height:80).clipShape(RoundedRectangle(cornerRadius:6))
                    Text("F\(f)").font(.caption).monospacedDigit().bold(f == index)
                }
            }
        }
        .task {
            let painter = ReviewPainter()
            for f in range {
                guard !Task.isCancelled else { return }
                let data = await painter.image(project,at:project.frameClock.seconds(f))
                guard !Task.isCancelled else { return }
                images[f] = data.flatMap { UIImage(data:$0) }
            }
            finished = true
        }
    }
}

/// Summary shared by the audit view and the conversation confirmation.
struct PictureNoteRows: View {
    let draft:PictureQCNotes.Draft
    let clock:FrameClock
    var body:some View {
        Text("仅添加候选复核点。不改画面、不移除现有标记，一次撤销。")
            .font(.footnote).foregroundStyle(.secondary)
        ForEach(draft.additions.indices,id:\.self) { i in
            let mark = draft.additions[i]
            VStack(alignment:.leading) {
                Text(verbatim:clock.timecode(draft.frames[i])).font(.caption.monospacedDigit())
                Text(verbatim:mark.name)
            }
        }
    }
}
