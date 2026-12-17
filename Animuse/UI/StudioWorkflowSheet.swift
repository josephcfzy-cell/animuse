import SwiftUI

/// Parameter editing never executes a command. Presets hold plain local
/// studio commands only. The live editor repeats validation when sent.
struct StudioWorkflowSheet:View {
    @EnvironmentObject private var vm:AppModel
    let use:(String)->Void
    @State private var filter = ""
    @State private var selected = StudioWorkflow.all[0]
    @State private var target = "星"
    @State private var args = "0 横 35 8"
    @State private var bodyText = ""
    @State private var name = ""
    @State private var status = ""
    @AppStorage("studio.local.edit.presets.v1") private var stored = "{}"

    private var saved:[String:String] {
        (try? JSONDecoder().decode([String:String].self,from:Data(stored.utf8))) ?? [:]
    }
    private func save(_ next:[String:String]) {
        guard next.count <= 24, let bytes = try? JSONEncoder().encode(next), bytes.count <= 65_536 else {
            status = "最多保存 24 条本机流程。"; return
        }
        stored = String(decoding:bytes,as:UTF8.self)
    }
    private func choose(_ row:StudioWorkflow) {
        selected = row
        if let op = row.edit {
            let parts = op.info.example.split(separator:" ",maxSplits:1)
            target = String(parts[0]); args = String(parts[1])
        }
    }
    private var command:String {
        if let op = selected.edit { return op.title + " " + target + " " + args }
        return selected.prompt
    }
    private var ready:Bool {
        selected.edit == nil || StudioBatchEdit.command(command) != nil
    }
    private var program:String { "制作流程：" + bodyText }
    private var validProgram:Bool {
        !bodyText.isEmpty && StudioWorkflow.parse(program)?.actions.isEmpty == false
    }
    private var subjects:[String] {
        if selected.edit == .blend || selected.edit == .parent { return vm.project.bones.map(\.name) }
        if let edit = selected.edit, [StudioBatchEdit.notes,.orbit,.balance,.ensemble,.reuse,.plates].contains(edit) { return [] }
        return vm.project.layers.map(\.name)
    }
    private var picker:some View {
        Section("工序") {
            TextField("按编号、功能或操作搜索",text:$filter)
            Picker("选择工序",selection:Binding(get:{selected.id},set:{ id in
                if let r = StudioWorkflow.all.first(where:{ $0.id == id }) { choose(r) }
            })) {
                ForEach(StudioWorkflow.all.filter { r in
                    r.id == selected.id || r.matches(filter)
                }) { r in Text(r.id + "  " + r.title).tag(r.id) }
            }
            Text(selected.note).font(.footnote).foregroundStyle(.secondary)
            if let status = selected.context(in:vm.project) { Text(status).font(.caption) }
            if let op = selected.edit {
                if let reason = op.missing(in:vm.project) {
                    Text("当前工程尚缺条件 · " + reason).font(.caption).foregroundStyle(.orange)
                }
                HStack {
                    TextField("目标",text:$target).textInputAutocapitalization(.never)
                    if !subjects.isEmpty {
                        Menu("从工程选择") {
                            ForEach(Array(subjects.prefix(256).enumerated()),id:\.offset) { _,s in
                                Button(s) { target = s }
                            }
                        }
                    }
                }
                Text(op.info.fields).font(.footnote)
                TextField("操作参数",text:$args,axis:.vertical).lineLimit(2...6)
                    .font(.system(.body,design:.monospaced)).textInputAutocapitalization(.never).autocorrectionDisabled()
                if !ready { Text("请检查数字范围、参数数量和分隔符。").foregroundStyle(.orange) }
            }
            Text(command).font(.footnote).textSelection(.enabled)
            Button("将此操作填入草稿") { use(command) }.disabled(!ready)
            ForEach(selected.separate,id:\.self) { step in
                Button("单独填入 · " + step) { use(step) }
            }
            if selected.edit != nil || ["R17","R18","C10","C12"].contains(selected.id) {
                Button("追加到下方流程") {
                    bodyText += (bodyText.isEmpty ? "" : "；") + command
                }.disabled(!ready)
            }
        }
    }
    private var presets:some View {
        Section {
            TextField("用分号分隔编辑步骤",text:$bodyText,axis:.vertical)
                .lineLimit(3...10).textInputAutocapitalization(.never).autocorrectionDisabled()
            if !bodyText.isEmpty && !validProgram { Text("请核对流程。仅支持可预演的注册编辑指令。").foregroundStyle(.orange) }
            Button("填入流程草稿") { use(program) }.disabled(!validProgram)
            TextField("给本机流程命名",text:$name)
            Button("存为本机预设") {
                var list = saved
                list[name] = bodyText
                status = ""; save(list)
            }.disabled(!validProgram || name.count > 32 || name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || saved[name] != nil)
            if !status.isEmpty { Text(status).foregroundStyle(.orange) }
            ForEach(saved.keys.sorted(),id:\.self) { key in
                HStack {
                    Button(key) { name = key; bodyText = saved[key] ?? "" }.buttonStyle(.borderless)
                    Spacer()
                    Button("删除",role:.destructive) {
                        var list = saved; list.removeValue(forKey:key); save(list)
                    }.buttonStyle(.borderless)
                }
            }
        } header: { Text("复用编辑流程") } footer: {
            Text("最多 8 步。流程文本保存在本机。打开预设后可换用当前工程的目标名称。发送后仍需预演，媒体、脚本和输出需单独操作。")
        }
    }
    var body:some View { Form { picker; presets }.navigationTitle("制作流程").navigationBarTitleDisplayMode(.inline) }
}
