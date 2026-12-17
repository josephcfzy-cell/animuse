import SwiftUI

struct StudioDirectoryButton:View {
    @EnvironmentObject private var vm:AppModel
    @Binding var draft:String
    @State private var open = false
    private var presentFromMenu: (() -> Void)?

    init(draft: Binding<String>, presentFromMenu: (() -> Void)? = nil) {
        _draft = draft
        self.presentFromMenu = presentFromMenu
    }

    var body: some View {
        if let presentFromMenu {
            // A Menu removes its rows from the view tree on selection. Its
            // persistent parent must own the sheet, not this transient row.
            Button(action:presentFromMenu) {
                Label("AI 工具目录",systemImage:"wrench.and.screwdriver")
            }.accessibilityIdentifier("studio.directory")
                .disabled(vm.chatBusy || vm.isPlanning || vm.isRecording)
        } else {
            panelButton
        }
    }
    private var panelButton: some View {
        Button { open = true } label: {
            Label("AI 工具",systemImage:"wrench.and.screwdriver")
                .font(.footnote.weight(.semibold)).padding(.horizontal,12).frame(minHeight:44)
        }.buttonStyle(.plain).accessibilityIdentifier("studio.directory")
            .disabled(vm.chatBusy || vm.isPlanning || vm.isRecording)
            .sheet(isPresented:$open) { StudioDirectorySheet(draft:$draft).environmentObject(vm) }
    }
}

struct StudioDirectorySheet:View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    @Binding var draft:String
    @State private var search = ""
    @State private var group:StudioDirectory.Group? = nil
    @State private var ids = [String]()
    @State private var request = ""
    @State private var replacement:String?
    private enum Access: String, CaseIterable {
        case all = "全部", edit = "工程编辑", review = "请求确认", scoped = "需指定", local = "仅本机"
    }
    @State private var access = Access.all
    private func route(_ item:StudioDirectory.Item) -> Access {
        if item.separateRequest { return .scoped }
        if StudioDirectory.reviewable[item.id] != nil || StudioDirectory.numericRecipes[item.id] != nil { return .review }
        return item.group == .edit ? .edit : .local
    }
    private var filtered:[StudioDirectory.Item] {
        let key = StudioToolFinder.folded(search)
        return StudioDirectory.items.filter { e in
            (access == .all || access == route(e)) && (group == nil || group == e.group) && (key.isEmpty ||
              StudioToolFinder.folded(e.title + e.id + e.prompt + e.description).contains(key))
        }
    }
    private func use(_ text:String) {
        if draft.isEmpty || draft == text { draft = text; dismiss() }
        else { replacement = text }
    }
    var body:some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        StudioWorkflowSheet(use:use)
                    } label: {
                        Label("制作流程与本机预设",systemImage:"list.bullet.rectangle")
                    }.accessibilityIdentifier("studio.workflows")
                }
                Section {
                    TextField("描述要处理的角色、图层或时间",text:$request,axis:.vertical).lineLimit(1...4)
                    ForEach(ids.indices,id:\.self) { i in
                        HStack {
                            Text("\(i+1)  " + (ChatPlanner.labels[ids[i]] ?? ids[i]))
                            Spacer()
                            Button("移除") { ids.remove(at:i) }.buttonStyle(.borderless)
                        }
                    }
                    Button(ids.isEmpty ? "用智能编排填入草稿" : "按所选顺序填入草稿") {
                        let prefix = ids.isEmpty ? "智能编排：" : "仅用工具 " + ids.joined(separator:",") + "："
                        use(prefix + request)
                    }.disabled(request.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                } header: { Text("组合工程编辑") } footer: {
                    Text("可指定 1–4 步，也可不选。智能编排最多 8 步，云端模式可能发起两次请求。发送后核对预演。文件和面板请单独使用。")
                }
                Picker("Agent 调用方式",selection:$access) {
                    ForEach(Access.allCases,id:\.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }.pickerStyle(.segmented)
                let entries = filtered
                Section {
                    ForEach(entries) { item in
                        DisclosureGroup {
                            if let recipe = StudioDirectory.numericRecipes[item.id] {
                                Text("可指定数字后申请确认 · " + recipe).font(.caption).textSelection(.enabled)
                            }
                            if !item.description.isEmpty { Text(item.description).font(.footnote).textSelection(.enabled) }
                            if let op = StudioRegistry.byID[item.id], let reason = StudioBatchEdit(rawValue:item.id)?.missing(in:vm.project) ?? op.prerequisite(in:vm.project) {
                                Text("请先满足条件 · " + reason).font(.caption).foregroundStyle(.orange)
                            }
                            if item.group == .edit {
                                Button("加入顺序  \(ids.count)/4") { ids.append(item.id) }
                                    .buttonStyle(.borderless).disabled(ids.count == 4)
                            }
                            if let call = StudioDirectory.sample(item) {
                                Button("填入本机 JSON 调用") { use(call) }.buttonStyle(.borderless)
                            }
                            Button("填入草稿") { use(item.prompt) }.buttonStyle(.borderless).disabled(item.prompt.isEmpty)
                        } label: {
                            VStack(alignment:.leading,spacing:4) {
                                Text(item.title).font(.body)
                                Text(route(item).rawValue + " · " + item.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: { Text("\(entries.count) 项 · 示例参数可修改") }
            }
            .navigationTitle("AI 工具目录").navigationBarTitleDisplayMode(.inline)
            .searchable(text:$search,prompt:"中文名称、ID 或参数")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement:.primaryAction) {
                    Menu(group?.rawValue ?? "全部") {
                        Button("全部") { group = nil }
                        ForEach(StudioDirectory.Group.allCases,id:\.self) { g in Button(g.rawValue) { group = g } }
                    }
                }
            }
            .confirmationDialog("替换现有输入？",isPresented:Binding(get:{replacement != nil},set:{if !$0 {replacement = nil}}),
                                titleVisibility:.visible,presenting:replacement) { text in
                Button("替换草稿") { draft = text; dismiss() }
            }
        }
    }
}
