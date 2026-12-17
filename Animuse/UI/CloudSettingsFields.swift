import SwiftUI

// Cloud model settings, one control per view. Inside a Form each of these is its own list row.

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

/// Presets for the two endpoints people actually use, and the key from the clipboard.
struct CloudQuickButtonsRow: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Button("GLM") {
                vm.cloudBaseURL = "https://open.bigmodel.cn/api/coding/paas/v4"
                if vm.cloudModel.isEmpty { vm.cloudModel = "glm-5.3-flash" }
                if vm.cloudProvider == .anthropic { vm.cloudProvider = .auto }
                vm.savePlannerSettings()
            }
            Button("Anthropic 官方") {
                vm.cloudBaseURL = "https://api.anthropic.com"
                vm.cloudProvider = .anthropic
                if vm.cloudModel.lowercased().hasPrefix("glm") { vm.cloudModel = "" }
                vm.savePlannerSettings()
            }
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

    private var modelChoices: [String] {
        var list = vm.detectedModels
        if !vm.cloudModel.isEmpty && !list.contains(vm.cloudModel) { list.insert(vm.cloudModel, at: 0) }
        return list
    }

    private var modelSelection: Binding<String> {
        Binding(get: { vm.cloudModel }, set: { name in
            guard name != vm.cloudModel else { return }
            vm.cloudModel = name
            vm.cloudStatus = ""
            vm.savePlannerSettings()
        })
    }

    var body: some View {
        HStack(spacing: 8) {
            Picker("模型", selection: modelSelection) {
                Text("自动探测").tag("")
                ForEach(modelChoices, id: \.self) { Text($0).tag($0) }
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
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CloudProtocolRow()
            CloudAddressRow()
            CloudKeyRow()
            CloudQuickButtonsRow()
            CloudModelRow()
            CloudStatusRow()
        }
    }
}
