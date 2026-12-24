import SwiftUI

// Cloud model settings, one control per view. Inside a Form each of these is its own list row.

struct CloudServicesRow: View {
    @EnvironmentObject var vm: AppModel
    @State private var adding = false
    @State private var removing = false
    @State private var renaming = false
    @State private var name = ""

    var body: some View {
        HStack {
            Menu {
                ForEach(vm.cloudServices) { service in
                    Button {
                        vm.selectCloudService(service.id)
                    } label: {
                        Label(service.name, systemImage: service.id == vm.activeCloudServiceID ? "checkmark" : "server.rack")
                    }
                }
                Divider()
                Button("重命名当前服务商", systemImage:"pencil") {
                    name = vm.cloudServices.first(where:{ $0.id == vm.activeCloudServiceID })?.name ?? ""
                    renaming = true
                }
                if vm.cloudServices.count > 1 {
                    Button(role:.destructive) { removing = true } label: {
                        Label("删除当前服务商",systemImage:"trash")
                    }
                }
            } label: {
                Label(vm.cloudServices.first(where:{ $0.id == vm.activeCloudServiceID })?.name ?? "服务商",systemImage:"server.rack")
                    .lineLimit(1)
            }
            .accessibilityIdentifier("cloud.services")
            Spacer()
            Button("添加",systemImage:"plus") { adding = true }
                .accessibilityIdentifier("cloud.service.add")
        }
        .buttonStyle(.borderless)
        .disabled(!vm.canChangeCloudService)
        .sheet(isPresented:$adding) { CloudServiceForm().environmentObject(vm) }
        .alert("重命名服务商",isPresented:$renaming) {
            TextField("名称",text:$name)
            Button("保存") { vm.renameCloudService(name) }
            Button("取消",role:.cancel) {}
        }
        .confirmationDialog("删除当前服务商及本机保存的 Key？",isPresented:$removing,titleVisibility:.visible) {
            Button("删除服务商",role:.destructive) { vm.removeCloudService(vm.activeCloudServiceID) }
        }
    }
}

private struct CloudServiceForm: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var key = ""
    @State private var model = ""
    @State private var provider = CloudProvider.auto
    @State private var failed = false

    private func preset(_ name:String, _ address:String, _ provider:CloudProvider, model:String = "") {
        self.name = name
        self.address = address
        self.provider = provider
        self.model = model
        key = ""
    }

    var body: some View {
        NavigationStack {
            Form {
                Menu("使用服务商预设") {
                    Button("OpenAI") { preset("OpenAI","https://api.openai.com/v1",.openAI) }
                    Button("Anthropic") { preset("Anthropic","https://api.anthropic.com",.anthropic) }
                    Button("智谱 GLM-5.4 · Anthropic") {
                        preset("智谱 GLM-5.4",CloudWire.GLM54Messages.address,.anthropic,model:CloudWire.GLM54Messages.model)
                    }
                    Button("智谱 GLM") { preset("智谱 GLM","https://open.bigmodel.cn/api/coding/paas/v4",.openAI,model:"glm-5.3-flash") }
                    Button("DeepSeek") { preset("DeepSeek","https://api.deepseek.com",.openAI,model:"deepseek-flash") }
                    Button("自定义服务商") { preset("","",.auto) }
                }
                TextField("服务商名称",text:$name)
                Picker("接口协议",selection:$provider) {
                    ForEach(CloudProvider.allCases) { Text($0.title).tag($0) }
                }
                TextField("API 地址",text:$address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("API Key",text:$key)
                TextField("模型名（可留空探测）",text:$model)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("cloud.service.model")
                if failed { Text("保存失败，请核对名称、接口地址和钥匙串。").foregroundStyle(Theme.red) }
            }
            .navigationTitle("添加 AI 服务商")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存") {
                        if vm.addCloudService(name:name,address:address,provider:provider,model:model,key:key) { dismiss() }
                        else { failed = true }
                    }
                    .disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || address.isEmpty)
                }
            }
        }
    }
}

struct ChatModelControls: View {
    @EnvironmentObject var vm: AppModel

    private var modelTitle: String {
        if vm.plannerKind == .cloud { return vm.cloudModel.isEmpty ? "自动选模型" : vm.cloudModel }
        return vm.plannerKind == .onDevice ? "端侧模型" : "内置指令"
    }

    var body: some View {
        HStack(spacing:12) {
            Menu {
                if vm.plannerKind == .cloud {
                    Picker("模型",selection:Binding(get:{ vm.cloudModel },set:vm.selectCloudModel)) {
                        Text("自动探测").tag("")
                        ForEach(vm.cloudModelChoices,id:\.self) { Text($0).tag($0) }
                    }
                    Button("刷新模型列表",systemImage:"arrow.clockwise") { Task { await vm.detectCloudModels() } }
                        .disabled(vm.detecting || vm.cloudAPIKey.isEmpty)
                }
                Menu("切换服务商") {
                    ForEach(vm.cloudServices) { service in
                        Button {
                            vm.selectCloudService(service.id)
                            if vm.cloudAPIKey.isEmpty { vm.showChatSettings = true }
                            else if vm.cloudModel.isEmpty, vm.detectedModels.isEmpty { Task { await vm.detectCloudModels() } }
                        } label: {
                            if vm.plannerKind == .cloud && service.id == vm.activeCloudServiceID {
                                Label(service.name,systemImage:"checkmark")
                            } else { Text(service.name) }
                        }
                    }
                }
                if OnDevicePlannerSupport.available {
                    Button("端侧模型") { vm.plannerKind = .onDevice; vm.savePlannerSettings() }
                }
                Button("内置指令") { vm.plannerKind = .builtin; vm.savePlannerSettings() }
                Button("AI 设置",systemImage:"gearshape") { vm.showChatSettings = true }
            } label: {
                Label(modelTitle,systemImage:"cpu")
                    .lineLimit(1)
            }
            .accessibilityIdentifier("chat.model")
            if vm.plannerKind == .cloud {
                Menu {
                    Picker("思考程度",selection:Binding(get:{ vm.cloudReasoning },set:vm.selectCloudReasoning)) {
                        ForEach(CloudReasoning.allCases) { Text($0.title).tag($0) }
                    }
                    Text("档位按模型支持映射。不支持调节的模型使用服务商默认值。")
                } label: {
                    Label(vm.cloudReasoning.title,systemImage:"brain")
                        .lineLimit(1)
                        .fixedSize(horizontal:true,vertical:false)
                }
                .accessibilityIdentifier("chat.reasoning")
                .accessibilityLabel("思考程度")
                .accessibilityValue(vm.cloudReasoning.title)
            }
            Spacer(minLength:0)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal,12)
        .disabled(!vm.canChangeCloudService)
    }
}

/// The protocol choice as three ordinary buttons. The system's segmented control sitting in a list row
/// drops taps on iOS 26 (right after the row appears and right after the choice changes); plain bordered
/// buttons in the same place respond every time.
struct CloudProtocolRow: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            ForEach(CloudProvider.allCases) { p in
                let on = vm.cloudProvider == p
                Button(p.title) { choose(p) }
                    .buttonStyle(SelectedChipStyle(selected: on))
                    .lineLimit(1)
                    .accessibilityIdentifier("cloud.protocol.\(p.rawValue)")
                    .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }

    private func choose(_ p: CloudProvider) {
        // GLM and other gateways can implement Anthropic Messages. Changing
        // wire format alone must not discard a manually selected model.
        vm.cloudProvider = p
        vm.savePlannerSettings()
    }
}

/// Pair the foreground and background explicitly, including disabled controls.
struct SelectedChipStyle: ButtonStyle {
    var selected: Bool
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(selected ? .semibold : .regular))
            .foregroundStyle(!enabled ? Theme.secondary : (selected ? Theme.onAccent : Theme.text))
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .background(
                !enabled ? Theme.panel : (selected ? Theme.accent : Theme.cardHighlight),
                in: Capsule()
            )
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}

struct CloudAddressRow: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        TextField("地址", text: $vm.cloudBaseURL, prompt: Text("地址").foregroundColor(Theme.secondary))
            .foregroundStyle(Theme.text)
            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            .onChange(of: vm.cloudBaseURL) { _, _ in vm.savePlannerSettings() }
    }
}

struct CloudKeyRow: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        SecureField("API Key", text: Binding(get: { vm.cloudAPIKey }, set: { value in
            vm.cloudAPIKey = value
            vm.savePlannerSettings(credentialChanged: true)
        }), prompt: Text("API Key").foregroundColor(Theme.secondary))
        .foregroundStyle(Theme.text)
        .accessibilityIdentifier("cloud.key")
    }
}

struct CloudQuickButtonsRow: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Button {
                let s = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if s.count > 10 {
                    vm.cloudAPIKey = s
                    vm.cloudStatus = "已从剪贴板读取 Key。"
                    vm.savePlannerSettings(credentialChanged: true)
                } else {
                    vm.cloudStatus = "剪贴板里没有 Key：先复制 API Key，再点这里。"
                }
            } label: {
                Label("读 Key", systemImage: "doc.on.clipboard")
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(SelectedChipStyle(selected: false))
        .font(.caption)
    }
}

struct CloudModelRow: View {
    @EnvironmentObject var vm: AppModel

    private var modelSelection: Binding<String> {
        Binding(get: { vm.cloudModel }, set: vm.selectCloudModel)
    }

    var body: some View {
        HStack(spacing: 8) {
            Picker("模型", selection: modelSelection) {
                Text("自动探测").tag("")
                ForEach(vm.cloudModelChoices, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("cloud.model.picker")
            Button {
                Task { await vm.detectCloudModels() }
            } label: {
                if vm.detecting { ProgressView().controlSize(.small) } else { Image(systemName: "antenna.radiowaves.left.and.right") }
            }
            .buttonStyle(SelectedChipStyle(selected: false))
            .disabled(vm.detecting || vm.cloudAPIKey.isEmpty)
            .accessibilityLabel("探测模型")
        }
        TextField("手填模型名（留空自动探测）", text: modelSelection, prompt: Text("手填模型名（留空自动探测）").foregroundColor(Theme.secondary))
            .foregroundStyle(Theme.text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier("cloud.model.manual")
        let model = vm.cloudModel.trimmingCharacters(in:.whitespacesAndNewlines)
        if CloudProvider.resolved(vm.cloudProvider,baseURL:vm.cloudBaseURL) == .anthropic,
           !model.isEmpty, vm.cloudModelInfo[model]?.maxTokens == nil {
            TextField("最大输出 token（留空自动获取）",text:Binding(
                get:{ vm.cloudModelLimits[model].map(String.init) ?? "" },
                set:{ text in
                    if text.isEmpty { vm.cloudModelLimits.removeValue(forKey:model) }
                    else if let count = Int(text), count > 0 { vm.cloudModelLimits[model] = count }
                    vm.savePlannerSettings()
                }))
                .keyboardType(.numberPad)
                .accessibilityIdentifier("cloud.model.providerOutput")
        }
    }
}

struct CloudStatusRow: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        Label2(text: vm.cloudStatus.isEmpty
            ? "协议：OpenAI = OpenAI 兼容接口，Anthropic = Anthropic 协议；选「自动」时按地址判断。模型留「自动探测」时，第一次使用会向接口查询可用模型并挑一个合适的。探测失败不等于无法对话；部分兼容服务不提供模型列表，可手填模型。Key 只存在钥匙串里。"
            : vm.cloudStatus)
    }
}

/// The same controls stacked, for places that scroll instead of listing (Advanced mode → AI panel).
struct CloudSettingsFields: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CloudServicesRow()
            CloudProtocolRow()
            CloudAddressRow()
            CloudKeyRow()
            CloudQuickButtonsRow()
            CloudModelRow()
            CloudStatusRow()
        }
        .disabled(!vm.canChangeCloudService)
    }
}
