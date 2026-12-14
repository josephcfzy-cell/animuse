import SwiftUI

struct FKFollowSheet:View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let boneID:UUID
    @State private var group:FKFollowEdit.Group = .rotation
    @State private var source:UUID?
    @State private var frames = "3"
    @State private var mix = "100"
    @State private var message = ""
    @State private var epoch:UUID?
    @State private var revision:Int?

    private var links:FKFollowSpec? { vm.project.bone(boneID)?.fkFollow }
    private var hasSelection:Bool { group.axes.contains { links?[$0] != nil } }

    var body: some View {
        NavigationStack {
            Form {
                if let follower=vm.project.bone(boneID) {
                    Section("跟随骨 · \(follower.name)") {
                        ForEach(FKFollowSpec.Axis.allCases,id:\.self) { axis in
                            if let link=links?[axis], let driver=vm.project.bone(link.source) {
                                LabeledContent(axis.title) {
                                    Text("\(driver.name) · \(link.frames) 帧 · \(link.mix, format:.percent)")
                                }
                            }
                        }
                        Picker("通道",selection:$group) {
                            ForEach(FKFollowEdit.Group.allCases,id:\.self) { g in Text(g.title).tag(g) }
                        }.pickerStyle(.segmented).accessibilityIdentifier("fkFollow.group")
                    }
                }
                Section("设置\(group.title)跟随") {
                    Picker("来源骨",selection:$source) {
                        Text("选择来源骨").tag(nil as UUID?)
                        ForEach(vm.project.orderedBones.filter { b in
                            b.id != boneID && !b.isIKTarget && !b.tags.contains("local-rig:anchor") && !b.tags.contains("local-rig:pin")
                        }) { b in Text(b.name).tag(Optional(b.id)) }
                    }.accessibilityIdentifier("fkFollow.source")
                    LabeledContent("延迟（帧）") {
                        TextField("−48 至 96",text:$frames).multilineTextAlignment(.trailing)
                            .keyboardType(.numbersAndPunctuation).accessibilityIdentifier("fkFollow.frames")
                    }
                    LabeledContent("混合（%）") {
                        TextField("1 至 100",text:$mix).multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad).accessibilityIdentifier("fkFollow.mix")
                    }
                    if group == .all {
                        Text("保存将替换旋转、平移和缩放三组的跟随关系。").font(.footnote)
                    }
                    Text("负帧数表示提前。平移和缩放各含 X、Y 双轴。读取来源骨的 FK 动画，不读取 IK 解算结果；解除即可恢复原关键帧。").font(.footnote)
                }
                Button("保存\(group.title)跟随") {
                    guard let source, let f=Int(frames),let percent=Double(mix.replacingOccurrences(of:",",with:"."))
                    else { message="请选择来源并输入数值。";return }
                    commit(.set(follower:boneID,source:source,frames:f,mix:percent/100,group:group))
                }.disabled(source == nil).accessibilityIdentifier("fkFollow.save")
                if hasSelection {
                    Button("解除\(group.title)跟随",role:.destructive) { commit(.clear(follower:boneID,group:group)) }
                        .accessibilityIdentifier("fkFollow.clear")
                }
                if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.red) }
            }.navigationTitle("实时错帧跟随")
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } } }
            .onAppear {
                guard epoch == nil else { return }
                epoch=vm.documentEpoch; revision=vm.revision; loadGroup()
            }
            .onChange(of:group) { _,_ in loadGroup() }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
        }
    }
    private func loadGroup() {
        let first=links?[group.axes[0]]
        message=""
        if let link=first, group.axes.allSatisfy({links?[$0] == link}) {
            source=link.source; frames=String(link.frames); mix=String(link.mix*100)
        } else {
            source=nil; frames="3"; mix="100"
        }
    }
    private func commit(_ edit:FKFollowEdit.Edit) {
        guard epoch == vm.documentEpoch else { dismiss(); return }
        guard revision == vm.revision else { message="工程已更新，请关闭后重开。"; return }
        do { try vm.editFKFollow(edit); dismiss() } catch { message=error.localizedDescription }
    }
}
