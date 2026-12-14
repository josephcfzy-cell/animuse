import SwiftUI

struct ActionCycleSheet:View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let actionID:UUID
    @State private var mode=ActionInstance.CycleMode.loop
    @State private var rate="1"
    @State private var phase="0"
    @State private var reverse=false
    @State private var failure=""
    @State private var epoch:UUID?
    private var item:ActionInstance? { vm.project.actionInstanceList.first { $0.id==actionID } }

    var body:some View {
        NavigationStack {
            Form {
                if let item {
                    Section("动作引用") {
                        Text(item.name).font(.headline)
                        if let source=vm.project.actionList.first(where:{ $0.id==item.clipID }) {
                            Text(String(format:"源时长 %.3f 秒 · 引用 %.3f–%.3f 秒",source.duration,item.start,item.end))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Section("循环播放") {
                        Picker("方式",selection:$mode) { ForEach(ActionInstance.CycleMode.allCases) { Text($0.title).tag($0) } }
                        TextField("速度倍数（0.125 – 8）",text:$rate).keyboardType(.decimalPad)
                        TextField("起始相位（0 – 1）",text:$phase).keyboardType(.decimalPad)
                        Toggle("倒放",isOn:$reverse)
                        Button("保存动作循环") {
                            guard let speed=Double(rate.replacingOccurrences(of:",",with:".")),
                                  let shift=Double(phase.replacingOccurrences(of:",",with:".")) else {
                                failure="请输入有效的速度与相位。";return
                            }
                            apply(.set(id:actionID,mode:mode,rate:speed,phase:shift,reverse:reverse))
                        }.accessibilityIdentifier("actionCycle.apply")
                        if item.cycle != nil {
                            Button("恢复按次数播放",role:.destructive) { apply(.clear(id:actionID)) }
                                .accessibilityIdentifier("actionCycle.clear")
                        }
                    }
                    Text("循环使用源动作和独立播放速度，并在引用结束时退出；不会复制关键帧。修改源动作会同时更新这里。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if !failure.isEmpty { Text(failure).foregroundStyle(.orange).font(.footnote) }
            }.navigationTitle("动作循环时钟")
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } } }
                .onAppear {
                    epoch=vm.documentEpoch
                    if let x=item?.cycle {
                        mode=x.mode;rate=String(x.rate);phase=String(x.phase);reverse=x.reverse
                    }
                }
                .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
        }
    }
    private func apply(_ edit:ActionCycleEdit.Edit) {
        guard epoch==vm.documentEpoch else {dismiss();return}
        do {try vm.setActionCycle(edit);dismiss()} catch { failure=error.localizedDescription }
    }
}
