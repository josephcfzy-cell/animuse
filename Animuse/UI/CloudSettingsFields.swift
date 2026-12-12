import SwiftUI

// Cloud model settings, one control per view. Inside a Form each of these is its own list row: a
// segmented picker nested in a stack inside a single row renders but does not take taps (iOS 26).

struct CloudProtocolRow: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        Picker("协议", selection: $vm.cloudProvider) {
            ForEach(CloudProvider.allCases) { p in Text(p.title).tag(p) }
        }
        .pickerStyle(.segmented)
        .onChange(of: vm.cloudProvider) { _, p in
            // A GLM model name is meaningless on Anthropic: switch to auto-detection.
            if p == .anthropic, vm.cloudModel.lowercased().hasPrefix("glm") { vm.cloudModel = "" }
            vm.savePlannerSettings()
        }
    }
}

struct CloudAddressRow: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        TextField("地址", text: $vm.cloudBaseURL)
            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            .onChange(of: vm.cloudBaseURL) { _, _ in vm.savePlannerSettings() }
    }
}

struct CloudKeyRow: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        SecureField("API Key", text: $vm.cloudAPIKey)
            .onChange(of: vm.cloudAPIKey) { _, _ in vm.savePlannerSettings() }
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
                if let s = UIPasteboard.general.string, s.count > 10 {
                    vm.cloudAPIKey = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    vm.savePlannerSettings()
                }
            } label: {
                Label("读 Key", systemImage: "doc.on.clipboard")
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(.bordered)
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

    var body: some View {
        HStack(spacing: 8) {
            Picker("模型", selection: Binding(get: { vm.cloudModel }, set: { vm.cloudModel = $0; vm.savePlannerSettings() })) {
                Text("自动探测").tag("")
                ForEach(modelChoices, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
            Button {
                Task { await vm.detectCloudModels() }
            } label: {
                if vm.detecting { ProgressView().controlSize(.small) } else { Image(systemName: "antenna.radiowaves.left.and.right") }
            }
            .buttonStyle(.bordered)
            .disabled(vm.detecting || vm.cloudAPIKey.isEmpty)
            .accessibilityLabel("探测模型")
        }
    }
}

struct CloudStatusRow: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        Label2(text: vm.cloudStatus.isEmpty
            ? "模型留「自动探测」时，第一次使用会向接口查询可用模型并挑一个合适的；协议选「自动」时按地址判断。Key 只存在钥匙串里。"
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
