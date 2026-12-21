import SwiftUI

/// Broader access than the original "on open" setting; confirm separately.
struct SavedReferenceToggle: View {
    @EnvironmentObject private var vm: AppModel
    let link: LinkedScene
    let available: Bool
    @State private var enabled = false
    @State private var confirming = false

    var body: some View {
        Toggle("工程打开期间跟随来源保存", isOn:Binding(get:{ enabled },set:{ value in
            if value { confirming = true }
            else if vm.setReferenceFollowsSaves(link,enabled:false) { enabled = false }
        }))
        .disabled(!available && !enabled)
        .accessibilityIdentifier("references.followSaved." + link.id.uuidString)
        .onAppear { enabled = vm.referenceFollowsSaves(link) }
        .onChange(of:link.sourceID) { _, _ in
            confirming = false
            enabled = vm.referenceFollowsSaves(link)
        }
        .onChange(of:link.sourceLayerID) { _, _ in
            confirming = false
            enabled = vm.referenceFollowsSaves(link)
        }
        .onChange(of:vm.docID) { _, _ in
            confirming = false
            enabled = vm.referenceFollowsSaves(link)
        }
        .alert("跟随来源的新保存版本？",isPresented:$confirming) {
            Button("启用") { enabled = vm.setReferenceFollowsSaves(link,enabled:true) }
            Button("取消",role:.cancel) {}
        } message: {
            Text("打开本工程期间，若此来源在 Animuse 内保存新版本，将在编辑空闲时合并。不会读取未保存的编辑或改写来源。可撤销；新增或冲突的来源关系请手动核对。本工程仍按原有的自动保存和 iCloud 设置处理。")
        }
    }
}
