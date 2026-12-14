import SwiftUI

/// A review is an immutable candidate, not a command that gets rerun with a
/// different selection, time cursor, or document under a presented sheet.
@MainActor
struct TimelineColumnSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    private let original: Project
    private let epoch: UUID
    private let revision: Int
    private let bone: UUID?
    private let layer: UUID?
    private let last: Int
    @State private var first: String
    @State private var count = "1"
    @State private var to: String
    @State private var action: Action = .move
    @State private var scope: Scope
    @State private var errorText: String?
    @State private var pending: Candidate?

    private enum Action: String, CaseIterable {
        case add = "新增键列", move = "移动键列", copy = "复制键列", delete = "删除键列"
    }
    private enum Scope: String, CaseIterable {
        case bone = "选中骨骼", layer = "选中图层", camera = "相机", bones = "全部骨骼", layers = "全部图层", all = "全部"
    }
    private struct Candidate {
        let project: Project
        let report: TimelineEditing.ColumnReport
        let frame: Int
        let scopeName: String
    }
    init(project:Project,epoch:UUID,revision:Int,frame:Int,bone:UUID?,layer:UUID?) {
        original = project; self.epoch = epoch; self.revision = revision
        self.bone = bone; self.layer = layer
        let end = (project.frameClock.count(seconds:project.duration) ?? 1)-1
        last = end
        _first = State(initialValue:String(frame))
        _to = State(initialValue:String(frame < end ? frame+1 : max(0,frame-1)))
        _scope = State(initialValue:bone != nil ? .bone : layer != nil ? .layer : .all)
    }

    private var fresh: Bool { vm.documentEpoch == epoch && vm.revision == revision && vm.project == original }
    private var targeting: Bool { action == .copy || action == .move }
    private func selection() throws -> TimelineEditing.ColumnScope {
        switch scope {
        case .bone:
            guard let bone else { throw TimelineEditing.ColumnProblem.missing }
            return .bone([bone])
        case .layer:
            guard let layer else { throw TimelineEditing.ColumnProblem.missing }
            return .layer([layer])
        case .camera: return .camera
        case .bones: return .bones
        case .layers: return .layers
        case .all: return .all
        }
    }
    private func label(_ scope: Scope) -> String {
        if scope == .bone, let b = original.bone(bone) { return "骨骼：\(b.name)" }
        if scope == .layer, let l = original.layer(layer) { return "图层：\(l.name)" }
        return scope.rawValue
    }
    private func prepare() {
        guard fresh else { return }
        var draft = original
        do {
            guard let f = Int(first), let n = Int(action == .add ? "1" : count),
                  let d = Int(targeting ? to : first) else { throw TimelineEditing.ColumnProblem.frame }
            let edit:TimelineEditing.ColumnEdit
            switch action {
            case .add: edit = .add
            case .move: edit = .move(d)
            case .copy: edit = .copy(d)
            case .delete: edit = .delete
            }
            let result = try TimelineEditing.editColumns(edit,scope:selection(),first:f,count:n,in:&draft)
            pending = Candidate(project:draft,report:result,frame:d,scopeName:label(scope))
            errorText = nil
        } catch { errorText = error.localizedDescription }
    }
    private func field(_ name:String,_ value:Binding<String>,_ id:String) -> some View {
        HStack {
            Text(name)
            TextField(name,text:value).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                .monospacedDigit().accessibilityIdentifier("timeline.columns." + id)
        }
    }
    private var controls: some View {
        Section {
            Picker("操作",selection:$action) {
                ForEach(Action.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }.accessibilityIdentifier("timeline.columns.operation")
            Picker("轨道",selection:$scope) {
                ForEach(Scope.allCases.filter { ($0 != .bone || bone != nil) && ($0 != .layer || layer != nil) },id:\.self) { item in
                    Text(label(item)).tag(item)
                }
            }.accessibilityIdentifier("timeline.columns.scope")
            field("起始帧",$first,"first")
            if action != .add { field("帧数",$count,"count") }
            if targeting { field("目标起始帧",$to,"to") }
        } header: {
            Text("\(original.frameClock.label) fps · 0–\(last) 帧")
        } footer: {
            Text(action == .add ? "保留现有曲线和键值，只记录可编辑的变换。"
                 : "仅作用于整帧变换键和切换键。目标冲突或越界将全部取消，不影响帧间键、声音和片长。")
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                if !fresh { Text("工程已更改，请关闭后重新打开。").foregroundStyle(.red) }
                if let draft = pending {
                    Section("确认\(action.rawValue)") {
                        Text(draft.scopeName)
                        Text("第 \(first) 帧起 · \(action == .add ? "1" : count) 帧" + (targeting ? " → 第 \(to) 帧" : ""))
                        Text("\(draft.report.rows) 条轨道 · \(draft.report.changed) 个键")
                        if draft.report.skipped > 0 {
                            Text("跳过 \(draft.report.skipped) 条受控或无法无损拆分的通道。")
                        }
                        Button("返回调整") { pending = nil }
                        Button(action.rawValue,role:action == .delete ? .destructive : nil) {
                            guard fresh else { return }
                            vm.commitTimelineColumns(original:original,result:draft.project,report:draft.report,
                                                     at:draft.frame,label:action.rawValue)
                            dismiss()
                        }.disabled(!fresh).accessibilityIdentifier("timeline.columns.apply")
                    }
                } else {
                    controls
                    if let errorText { Text(errorText).foregroundStyle(.red) }
                    Button("核对更改") { prepare() }.disabled(!fresh)
                        .accessibilityIdentifier("timeline.columns.prepare")
                }
            }
            .navigationTitle("多轨键列").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
}
