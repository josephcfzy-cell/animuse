import SwiftUI
import UIKit
import Combine

/// All writes are staged, including preset replacement/deletion. The source
/// snapshot deliberately stays fixed while another iPad window can write.
struct EditorDeskSheet: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var source: EditorDesk.Book
    @State private var live: EditorDesk.Layout
    @State private var draft: EditorDesk.Snapshot
    @State private var page = 0
    @State private var name = ""
    @State private var search = ""
    @State private var selected: EditorDesk.Command?
    @State private var message: String?
    @State private var history: EditorDesk.Proposal?

    init(book: EditorDesk.Book, live: EditorDesk.Layout) {
        _source = State(initialValue:book)
        _live = State(initialValue:live)
        _draft = State(initialValue:book.capturing(live))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing:0) {
                Picker("工作区选项",selection:$page) {
                    Text("布局").tag(0); Text("快捷键").tag(1); Text("预设").tag(2)
                }.pickerStyle(.segmented).padding(.horizontal).padding(.bottom,8)
                Form {
                    if let history {
                        Section("核对后应用") {
                            Text(verbatim:history.explanation)
                            Button("放弃这次撤回或恢复") { self.history = nil }
                        }
                    } else {
                        switch page {
                        case 1: keySection
                        case 2: presetSection
                        default: layoutSection
                        }
                    }
                }
            }
            .navigationTitle("工作区与快捷键")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("取消") { dismiss() }.accessibilityIdentifier("desk.cancel")
                }
                ToolbarItem(placement:.confirmationAction) {
                    Button("应用") { apply() }.accessibilityIdentifier("desk.apply")
                        .disabled(history == nil && source.current == draft && live == draft.active.layout)
                }
            }
            .alert("无法应用工作区",isPresented:Binding(get:{message != nil},set:{if !$0 { message = nil }})) {
                Button("知道了") { message = nil }
            } message: { Text(message ?? "") }
            .sheet(item:$selected) { command in
                DeskShortcutEditor(command:command,profile:$draft.active)
            }
        }
    }

    private func apply() {
        do {
            let proposal = try history ?? EditorDesk.prepare(.draft(draft),in:source,live:live)
            try vm.commitDesk(proposal)
            dismiss()
        } catch { message = error.localizedDescription }
    }

    @ViewBuilder private var layoutSection: some View {
        Section {
            Text(draft.active.layout.summary).font(.callout.monospacedDigit())
                .accessibilityIdentifier("desk.summary")
            Picker("停靠",selection:$draft.active.layout.dock) {
                ForEach(EditorDesk.Dock.allCases,id:\.self) { d in Text(d.title).tag(d) }
            }.pickerStyle(.segmented)
            Stepper("侧栏宽度 · \(draft.active.layout.width) 点",value:$draft.active.layout.width,in:316...570,step:2)
            Stepper("底栏高度 · \(draft.active.layout.height) 点",value:$draft.active.layout.height,in:168...600,step:2)
        } header: { Text("面板布局") } footer: {
            Text("窄窗口和时间轴会临时停靠到底部。保存时沿用理想尺寸，不记录屏幕方向。")
        }
        Section("启动时显示") {
            Toggle("显示面板",isOn:$draft.active.layout.showPanel).accessibilityIdentifier("desk.showPanel")
            Picker("当前面板",selection:$draft.active.layout.panel) {
                ForEach(EditorDesk.panels) { item in Text(item.title).tag(item) }
            }
            Toggle("显示工具栏",isOn:$draft.active.layout.showTools).accessibilityIdentifier("desk.showTools")
            Picker("当前工具",selection:$draft.active.layout.tool) {
                ForEach(EditorDesk.tools) { item in Text(item.title).tag(item) }
            }
            Toggle("骨骼",isOn:$draft.active.layout.bones)
            Toggle("洋葱皮",isOn:$draft.active.layout.onion)
            Picker("跳转色标",selection:$draft.active.layout.colorJump) {
                ForEach(EditorDesk.ColorJump.allCases,id:\.self) { c in Text(c.title).tag(c) }
            }
        }
        Section("自定义顺序") {
            NavigationLink("面板顺序") { DeskOrder(items:$draft.active.layout.tabs,title:"面板顺序") }
            NavigationLink("工具顺序") { DeskOrder(items:$draft.active.layout.strip,title:"工具顺序") }
        }
        Section {
            Button("恢复默认布局") { draft.active.layout = EditorDesk.Layout() }
        } footer: {
            Text("设置仅保存在本机，不写入工程。面板或工具栏收起后，可从顶部「更多」重新显示。")
        }
    }

    @ViewBuilder private var keySection: some View {
        Section {
            TextField("搜索命令或按键",text:$search).autocorrectionDisabled()
                .accessibilityIdentifier("desk.search")
            Button("还原默认快捷键") { draft.active.shortcuts = EditorDesk.Profile.defaults }
        } footer: {
            Text("更改仅在应用后生效。全局跳转查找全部轨道；时间轴菜单只查当前筛选。输入文字时请使用系统快捷键。")
        }
        Section("高级编辑器 · \(EditorDesk.Command.allCases.count) 项") {
            ForEach(EditorDesk.Command.allCases.filter(matches)) { cmd in
                Button {
                    selected = cmd
                } label: {
                    HStack {
                        Text(cmd.title).foregroundStyle(.primary)
                        Spacer()
                        Text(draft.active.shortcuts[cmd.rawValue]?.title ?? "未分配")
                            .font(.body.monospaced()).foregroundStyle(.secondary)
                    }.frame(minHeight:36).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("desk.key." + cmd.rawValue)
            }
        }
    }

    private func matches(_ command: EditorDesk.Command) -> Bool {
        if search.isEmpty { return true }
        let chord = draft.active.shortcuts[command.rawValue]
        let terms = [command.rawValue,command.title,chord?.wire ?? "",chord?.title ?? ""]
        return terms.contains { $0.localizedCaseInsensitiveContains(search) }
    }

    @ViewBuilder private var presetSection: some View {
        Section {
            Text(draft.active.layout.summary).font(.callout)
            TextField("新工作区名称",text:$name).accessibilityIdentifier("desk.name")
            Button("将草稿存为预设") {
                do { try draft.save(name); name = "" }
                catch { message = error.localizedDescription }
            }.accessibilityIdentifier("desk.save").disabled(name.isEmpty)
        } header: { Text("本机预设 · \(draft.presets.count)/16") } footer: {
            Text("预设同时保存布局、显示选项和整套快捷键。所有变动都需点右上角「应用」才会保存。")
        }
        if !draft.presets.isEmpty {
            Section("我的工作区") {
                ForEach(draft.presets) { preset in
                    HStack {
                        recall(preset)
                        Spacer()
                        Menu {
                            Button("用当前草稿更新") {
                                do { try draft.save(preset.name,update:true) }
                                catch { message = error.localizedDescription }
                            }
                            Button("删除预设",role:.destructive) {
                                do { try draft.remove(preset.name) }
                                catch { message = error.localizedDescription }
                            }
                        } label: { Image(systemName:"ellipsis.circle").frame(width:44,height:44) }
                            .accessibilityLabel("管理" + preset.name)
                    }
                }
            }
        }
        Section("内置工作区") { ForEach(EditorDesk.factory) { item in recall(item) } }
        Section("仅撤回工作区，保留工程") {
            Button("撤回上次设置") { prepareHistory(.undo) }.disabled(source.previous == nil)
            Button("恢复上次设置") { prepareHistory(.redo) }.disabled(source.future == nil)
        }
    }

    private func recall(_ preset: EditorDesk.Preset) -> some View {
        Button {
            draft.active = preset.profile
        } label: {
            HStack {
                VStack(alignment:.leading,spacing:3) {
                    Text(preset.name)
                    Text(preset.profile.layout.summary).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if draft.active == preset.profile { Image(systemName:"checkmark") }
            }.contentShape(Rectangle())
        }.buttonStyle(.borderless).accessibilityIdentifier("desk.preset." + preset.id)
    }
    private func prepareHistory(_ action: EditorDesk.Change) {
        do { history = try EditorDesk.prepare(action,in:source,live:live) }
        catch { message = error.localizedDescription }
    }
}

private struct DeskOrder: View {
    @Binding var items: [EditorDesk.Command]
    let title: String
    var body: some View {
        List {
            ForEach(items) { item in Text(item.title) }
                .onMove { from,to in items.move(fromOffsets:from,toOffset:to) }
        }.environment(\.editMode,.constant(.active))
            .navigationTitle(title)
    }
}

private struct DeskShortcutEditor: View {
    let command: EditorDesk.Command
    @Binding var profile: EditorDesk.Profile
    @State private var key: EditorDesk.Chord
    @Environment(\.dismiss) private var dismiss
    @State private var errorText = ""
    init(command: EditorDesk.Command, profile: Binding<EditorDesk.Profile>) {
        self.command = command; _profile = profile
        _key = State(initialValue:profile.wrappedValue.shortcuts[command.rawValue] ?? .init("r",shift:true))
    }
    private var conflict: EditorDesk.Command? {
        guard let owner = profile.owner(of:key), owner != command else { return nil }
        return owner
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(key.title).font(.title.monospaced()).frame(maxWidth:.infinity)
                    Picker("⌘ 主键",selection:$key.key) {
                        ForEach(EditorDesk.Chord.keys,id:\.self) { label in Text(label.uppercased()).tag(label) }
                    }
                    Toggle("⇧ Shift",isOn:$key.shift)
                    Toggle("⌥ Option",isOn:$key.option)
                    Toggle("⌃ Control",isOn:$key.control)
                }
                Section {
                    if !key.valid { Text("系统保留或不支持的组合。").foregroundStyle(.red) }
                    else if let owner = conflict {
                        Text("当前属于「\(owner.title)」。").foregroundStyle(.secondary)
                        Button(profile.shortcuts[command.rawValue] == nil ? "转移到本命令" : "交换两项快捷键") { assign(key,swap:true) }
                    } else {
                        Button("分配按键") { assign(key) }.accessibilityIdentifier("desk.assign")
                    }
                    if profile.shortcuts[command.rawValue] != nil {
                        Button("取消此项绑定",role:.destructive) { assign(nil) }.accessibilityIdentifier("desk.unbind")
                    }
                    if !errorText.isEmpty { Text(errorText).foregroundStyle(.red) }
                }
            }.navigationTitle(command.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
    private func assign(_ chord: EditorDesk.Chord?, swap: Bool = false) {
        do { try profile.set(command,to:chord,swap:swap); dismiss() }
        catch { errorText = error.localizedDescription }
    }
}

/// One registration per live command, not per copy of its toolbar/menu item.
/// Keep the buttons mounted outside scrolling or collapsed panel content.
struct DeskKeyShelf: View {
    @EnvironmentObject var vm: AppModel
    @State private var editing = false
    let active: Bool
    private func modifiers(_ chord: EditorDesk.Chord) -> EventModifiers {
        var set: EventModifiers = [.command]
        if chord.shift { set.insert(.shift) }
        if chord.option { set.insert(.option) }
        if chord.control { set.insert(.control) }
        return set
    }
    var body: some View {
        ZStack {
            if active && !editing && !vm.deskOpen && !vm.inputActive && vm.pendingStudioHandoff == nil && vm.pendingStudioReview == nil {
                ForEach(EditorDesk.Command.allCases) { command in
                    if let chord = vm.deskBook.current.active.shortcuts[command.rawValue], let key = chord.key.first {
                        Button(command.title) { vm.runDeskChord(chord,expecting:command,typing:editing) }
                            .keyboardShortcut(KeyEquivalent(key),modifiers:modifiers(chord))
                    }
                }
            }
        }
        .frame(width:1,height:1).clipped().foregroundStyle(.clear)
        .accessibilityHidden(true).allowsHitTesting(false)
        .onReceive(NotificationCenter.default.publisher(for:UITextField.textDidBeginEditingNotification)) { _ in editing = true }
        .onReceive(NotificationCenter.default.publisher(for:UITextField.textDidEndEditingNotification)) { _ in editing = false }
        .onReceive(NotificationCenter.default.publisher(for:UITextView.textDidBeginEditingNotification)) { _ in editing = true }
        .onReceive(NotificationCenter.default.publisher(for:UITextView.textDidEndEditingNotification)) { _ in editing = false }
    }
}
