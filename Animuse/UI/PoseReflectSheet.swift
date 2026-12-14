import SwiftUI

struct PoseReflectSheet:View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var root:UUID?
    @State private var pairs:[PairRow]=[PairRow()]
    @State private var mode=PoseReflectEdit.Mode.swap
    @State private var isolated = true
    @State private var axis = PoseReflectEdit.Axis.bindVertical
    @State private var epoch:UUID?
    private var rig: Project {
        guard isolated, let frame = try? PoseReflectEdit.frame(at:vm.currentTime,in:vm.project) else { return vm.project }
        return vm.project.parented(at:vm.project.frameClock.seconds(frame))
    }
    @State private var message=""
    private struct PairRow:Identifiable {
        let id=UUID()
        var first:UUID?
        var second:UUID?
    }
    private var branches:[Bone] {
        if let root {
            let active=rig
            let ids=Set(active.descendants(ofBone:root))
            return active.orderedBones.filter{ids.contains($0.id) && !$0.isIKTarget}
        }
        return []
    }
    private var roots:[Bone] {
        let active=rig
        let parents=Set(active.bones.compactMap(\.parentID))
        return active.orderedBones.filter { parents.contains($0.id) }
    }
    var body:some View {
        NavigationStack {
            Form {
                Section("在当前帧镜像") {
                    Text(vm.frameLabel).monospacedDigit()
                    Toggle("只改当前帧",isOn:$isolated).accessibilityIdentifier("poseReflect.singleFrame")
                    if isolated {
                        Picker("镜像轴",selection:$axis) {
                            ForEach(PoseReflectEdit.Axis.allCases) { Text($0.title).tag($0) }
                        }.accessibilityIdentifier("poseReflect.axis")
                    }
                    Text(isolated ? "镜像骨骼两端，保留各自厚度。绑定竖轴跟随身体转动。可跨不同父骨，在相邻帧加保护键。"
                         : "相对绑定姿态镜像变换键，前后会补间。父骨不同时也请配对。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Picker("骨架根",selection:$root) {
                        Text("选择根骨").tag(nil as UUID?)
                        ForEach(roots) { b in
                            Text(b.name).tag(Optional(b.id))
                        }
                    }.accessibilityIdentifier("poseReflect.root")
                    Picker("方向",selection:$mode) {
                        ForEach(PoseReflectEdit.Mode.allCases) {Text($0.title).tag($0)}
                    }
                }
                Section("对应骨骼") {
                    ForEach($pairs) { $row in
                        VStack {
                            bonePicker("左列骨骼",$row.first)
                            bonePicker("右列骨骼",$row.second)
                            if pairs.count>1 { Button("移除此对",role:.destructive) {pairs.removeAll{$0.id==row.id}} }
                        }
                    }
                    Button("添加一对") {pairs.append(PairRow())}.disabled(pairs.count>=32)
                    Button("建议同名左右配对") {suggest()}.disabled(root==nil).accessibilityIdentifier("poseReflect.suggest")
                }
                if !message.isEmpty {Text(message).foregroundStyle(.orange).font(.footnote)}
                Button("写入镜像姿势") {commit()}
                    .disabled(root==nil || pairs.contains { $0.first==nil || $0.second==nil })
                    .accessibilityIdentifier("poseReflect.apply")
            }.navigationTitle("按配对镜像")
                .toolbar {ToolbarItem(placement:.cancellationAction) {Button("关闭"){dismiss()}}}
                .onAppear {vm.pause(); epoch=vm.documentEpoch;root=roots.first?.id}
                .onChange(of:isolated) {_,_ in
                    if !roots.contains(where: { $0.id == root }) { root = roots.first?.id }
                    message=""
                }
                .onChange(of:root) {_,_ in pairs=[PairRow()];message=""}
                .onChange(of:vm.documentEpoch) {_,_ in dismiss()}
        }
    }
    private func bonePicker(_ title:String,_ value:Binding<UUID?>)->some View {
        Picker(title,selection:value) {
            Text("请选择").tag(nil as UUID?)
            ForEach(branches) {Text($0.name).tag(Optional($0.id))}
        }
    }
    private func suggest() {
        guard let root else {return}
        do {
            let frame=try PoseReflectEdit.frame(at:vm.currentTime,in:vm.project)
            let active=isolated ? vm.project.frameClock.seconds(frame) : vm.currentTime
            let found=try PoseReflectEdit.suggestedPairs(root:root,in:vm.project,at:active)
            guard !found.isEmpty else {message="没有找到唯一的常见左右名称，请手动配对。";return}
            pairs=found.map { PairRow(first:$0.first,second:$0.second) }
            message=""
        } catch {message=error.localizedDescription}
    }
    private func commit() {
        guard epoch==vm.documentEpoch,let root else {dismiss();return}
        let actual=pairs.compactMap {a->PoseReflectEdit.Pair? in
            guard let x=a.first,let y=a.second else{return nil}
            return PoseReflectEdit.Pair(first:x,second:y)
        }
        guard actual.count==pairs.count else{return}
        do {try vm.reflectPose(root:root,pairs:actual,mode:mode,isolated:isolated,axis:axis);dismiss()}
        catch {message=error.localizedDescription}
    }
}
