import SwiftUI

struct CelExposureSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = "逐帧画格"
    private var frame: Int { Int(min(86_399 * 240, max(0, vm.currentTime * vm.project.frameRate)).rounded()) }

    var body: some View {
        NavigationStack {
            Form {
                Section("画格轨") {
                    TextField("名称", text: $name).accessibilityIdentifier("cels.name")
                    Button("新建画格轨") { vm.createCelTrack(name) }
                        .accessibilityIdentifier("cels.create")
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    NavigationLink {
                        CelTransferView(handoff:nil,root:vm.selectedCelTrack,start:frame)
                    } label: {
                        Label("跨工程画稿库", systemImage:"square.stack.3d.up")
                    }.accessibilityIdentifier("cels.portable")
                    if vm.project.layers.contains(where: CelExposure.isTrack) {
                        NavigationLink {
                            CelXSheet(project: vm.project, selected: vm.selectedCelTrack, time: vm.currentTime)
                        } label: {
                            Label("多轨曝光表与画稿库", systemImage: "tablecells")
                        }
                        .accessibilityIdentifier("cels.sheet")
                    }
                    ForEach(vm.project.sortedLayers.filter(CelExposure.isTrack)) { layer in
                        Button {
                            vm.selectLayer(layer.id)
                        } label: {
                            HStack {
                                Text(layer.name)
                                Spacer()
                                if vm.selectedCelTrack == layer.id {
                                    Image(systemName: "checkmark.circle.fill").accessibilityLabel("已选中")
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let root = vm.selectedCelTrack {
                    Section("当前：第 \(frame) 帧") {
                        HStack {
                            Button("上一帧") { vm.pause(); step(-1) }.buttonStyle(.bordered)
                            Button("下一帧") { vm.pause(); step(1) }.buttonStyle(.bordered)
                        }
                        if vm.project.layer(root)?.anim.switchIndex.isMuted == true {
                            Button("当前显示默认画稿 · 恢复换画并继续绘制") {
                                vm.setTimelineMute(false,row:.switchLayer(root))
                            }.accessibilityIdentifier("cels.unmute")
                        }
                        Button("在此放空白画格") { vm.exposeCel(root: root, mode: .blank) }
                        Button("在此复制当前画稿") { vm.exposeCel(root: root, mode: .duplicate) }
                        Button("在此重复使用当前画稿") { vm.exposeCel(root: root, mode: .reuse) }
                        Button("回到画布绘制") { vm.tool = .draw; dismiss() }
                            .accessibilityIdentifier("cels.draw")
                        if let error = vm.toast, vm.toastIsError {
                            Text(error).font(.footnote).foregroundStyle(Theme.red)
                        }
                    }
                    Section("曝光切点") {
                        ForEach(CelExposure.rows(rootID: root, in: vm.project)) { row in
                            HStack {
                                Button {
                                    vm.pause()
                                    vm.scrub(to: row.time)
                                } label: {
                                    Text("第 \(Int((row.time * vm.project.frameRate).rounded())) 帧")
                                        .monospacedDigit()
                                }
                                .buttonStyle(.borderless)
                                Spacer()
                                Text(row.drawing.name)
                                if row.drawing.art?.isEmpty != false {
                                    Text("空白").font(.caption).foregroundStyle(.secondary)
                                }
                                Menu {
                                    Button("提前 1 帧") { vm.shiftCelExposure(root: root, from: row.time, by: -1) }
                                    Button("推后 1 帧") { vm.shiftCelExposure(root: root, from: row.time, by: 1) }
                                    Button("移除切点（保留画稿）", role: .destructive) {
                                        vm.removeCelExposure(root: root, at: row.time)
                                    }
                                } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("切点操作") }
                                .disabled(row.time == 0)
                            }
                        }
                    }
                }
                Text("画稿保持到下一个切点。画笔在保持段的任意空帧落笔会新建空白画格。重复使用同一画稿时，改其中一格会同步改重复格；想独立修改就先复制。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle("逐帧画格")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }

    private func step(_ count: Int) {
        let fps = max(1,vm.project.frameRate)
        let last = (ceil(vm.project.duration * fps - 1e-8) - 1) / fps
        vm.scrub(to: max(0, min(last, Double(frame + count) / fps)))
    }
}
