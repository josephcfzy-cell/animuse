import SwiftUI

struct GroupCompositeControls: View {
    @EnvironmentObject private var vm:AppModel
    let layer:Layer
    @State private var split: GroupMaskSplitDraft?
    @State private var routing: MemberMaskDraft?
    var body:some View {
        let active = layer.isolatedGroup == true
        VStack(alignment:.leading,spacing:8) {
            Toggle("隔离合成",isOn:Binding(get:{ active },set:{ isolated in
                vm.setGroupComposite(id:layer.id, isolated:isolated,
                                     blend:isolated ? layer.blendMode ?? .normal : .normal)
            })).accessibilityIdentifier("composite.isolate")
            if active {
                HStack {
                    Picker("整组混合",selection:Binding(get:{ layer.blendMode ?? .normal },
                          set:{ vm.setGroupComposite(id:layer.id,isolated:true,blend:$0) })) {
                        ForEach(BlendMode.allCases,id:\.self) { Text($0.displayName).tag($0) }
                    }.pickerStyle(.menu).accessibilityIdentifier("composite.blend")
                    Spacer()
                    Label2(text:"组蒙版")
                    MaskStackMenu(layer:layer).id(layer.id)
                }
                Button {
                    vm.pause()
                    routing = MemberMaskDraft(target:layer,epoch:vm.documentEpoch,revision:vm.revision,
                                               members:vm.project.sortedLayers.filter { $0.parentID == layer.id })
                } label: {
                    Label("联动组蒙版 · " + (layer.memberMask?.seed.title ?? "关闭"),systemImage:"square.stack.3d.up")
                }.accessibilityIdentifier("composite.memberMask")
                if layer.maskLayerID != nil && layer.memberMask == nil {
                    Button("分发组蒙版，设置例外…") {
                        vm.pause()
                        split = GroupMaskSplitDraft(target:layer.id,epoch:vm.documentEpoch,revision:vm.revision,
                                                    members:vm.project.sortedLayers.filter { $0.parentID == layer.id })
                    }.accessibilityIdentifier("composite.splitMask")
                }
                if vm.project.camera.multiplane?.enabled == true {
                    Text(GroupCompositeEdit.depthSummary(for:layer.id,in:vm.project))
                        .font(.caption.monospacedDigit()).foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("composite.depthSummary")
                    Text("每个子层按自己的距离投影和虚化，再合成整组。整组距离决定它与组外图层的前后关系。")
                        .font(.caption).foregroundStyle(Theme.secondary)
                }
                Text("组内先合成，再叠加到背景。下方不透明度轨道控制整组，关闭隔离前需移除组蒙版。")
                    .font(.caption).foregroundStyle(Theme.secondary)
            } else {
                Text("穿透：每个子层分别与背景混合。开启隔离可为整组调透明度或设置蒙版。")
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
        }
        .sheet(item:$routing) { draft in MemberMaskSheet(draft:draft).environmentObject(vm) }
        .sheet(item:$split) { draft in GroupMaskSplitSheet(draft:draft).environmentObject(vm) }
    }
}

private struct MemberMaskDraft: Identifiable {
    let id = UUID()
    let target: Layer
    let epoch: UUID
    let revision: Int
    let members: [Layer]
}

private struct MemberMaskSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let draft: MemberMaskDraft
    @State private var seed: MemberMask.Seed?
    @State private var roles: [UUID:MemberMask.Role]
    @State private var fillSources: Set<UUID>
    @State private var expandedSources: Set<UUID>
    @State private var addition: UUID?
    @State private var problem = ""

    init(draft: MemberMaskDraft) {
        self.draft = draft
        _seed = State(initialValue:draft.target.memberMask?.seed)
        let original = draft.target.memberMask?.rules ?? []
        _roles = State(initialValue:Dictionary(original.map { ($0.child,$0.role) },uniquingKeysWith:{ first,_ in first }))
        _fillSources = State(initialValue:Set(original.filter { $0.excludeStrokes == true }.map(\.child)))
        _expandedSources = State(initialValue:Set(original.filter { $0.expandPixel == true }.map(\.child)))
    }

    private var stale: Bool { draft.epoch != vm.documentEpoch || draft.revision != vm.revision }
    private var policy: MemberMask? {
        guard let seed else { return nil }
        let rules = draft.members.compactMap { child in
            roles[child.id].map { MemberMask.Rule(child:child.id,role:$0,
                                                 excludeStrokes:fillSources.contains(child.id) ? true : nil,
                                                 expandPixel:expandedSources.contains(child.id) ? true : nil) }
        }
        return MemberMask(seed:seed,rules:rules)
    }
    private var changed: Bool {
        let old = draft.target.memberMask
        if addition != nil && seed != nil { return true }
        guard seed == old?.seed else { return true }
        guard let old else { return false }
        return old.rules.count != roles.count || old.rules.contains {
            roles[$0.child] != $0.role || fillSources.contains($0.child) != ($0.excludeStrokes == true) ||
                expandedSources.contains($0.child) != ($0.expandPixel == true)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("初始蒙版") {
                    Picker("底色",selection:$seed) {
                        Text("关闭联动").tag(MemberMask.Seed?.none)
                        ForEach(MemberMask.Seed.allCases,id:\.self) { mode in
                            if mode != .stack || draft.target.maskLayerID != nil {
                                Text(mode.title).tag(Optional(mode))
                            }
                        }
                    }.accessibilityIdentifier("composite.memberMaskSeed")
                    if seed == .stack {
                        Text("原组蒙版用作起点，不再遮罩整组。关闭联动后还原。")
                    } else if seed != nil && draft.target.maskLayerID != nil {
                        Text("原组蒙版仍然作用于整组，包括豁免层。若要只让部分图层继承它，请选「沿用组栈」。")
                    } else if seed == nil {
                        Text("关闭时恢复原有蒙版和眼睛状态。不复制或删除画稿。")
                    }
                }
                if seed != nil {
                    if draft.target.parentID == nil {
                        Section("加入画稿") {
                            Picker("移入组内顶层",selection:$addition) {
                                Text("不移动").tag(UUID?.none)
                                ForEach(vm.project.sortedLayers.filter { row in
                                    row.parentID == nil && row.isRenderable &&
                                        (row.kind != .particle || (vm.project.camera.multiplane?.enabled != true &&
                                            CompositeMaskGraph.eligibleParticle(row) && roles.values.contains(where:{ $0.composited }))) &&
                                        row.jointPatch == nil && row.stageLane == nil
                                }) { child in Text(child.name).tag(Optional(child.id)) }
                            }.accessibilityIdentifier("composite.addReceiver")
                            Text("将独立的顶层画稿移入组内，自动接收蒙版和组变换。保留关键帧。").font(.footnote)
                        }
                    }
                    Section("直接子层 · 按图层顺序从底到顶") {
                        Text("接收层和新加入的图层会跟随列表中排在它前面的操作。每个来源只影响后续层。豁免只跳过联动，不清除本层蒙版。")
                            .font(.footnote)
                        ForEach(draft.members) { child in
                            Picker(child.name,selection:Binding<MemberMask.Role?>(
                                get:{ roles[child.id] },
                                set:{ role in
                                    roles[child.id] = role
                                    if role == nil || role == .skip || role?.silhouettes == true || role?.composited == true {
                                        fillSources.remove(child.id)
                                    }
                                    if role == nil || role == .skip || role?.silhouettes == true {
                                        expandedSources.remove(child.id)
                                    }
                                    problem = ""
                                }
                            )) {
                                Text("接收").tag(MemberMask.Role?.none)
                                ForEach(MemberMask.Role.allCases,id:\.self) { role in
                                    if mayChoose(role,for:child) {
                                        Text(role.title).tag(Optional(role))
                                    }
                                }
                            }.accessibilityIdentifier("composite.memberRole." + child.id.uuidString)
                            if let role = roles[child.id], role != .skip, !role.silhouettes {
                                Toggle("向外扩一像素 · " + child.name,isOn:Binding(
                                    get:{ expandedSources.contains(child.id) },
                                    set:{ value in
                                        if value { expandedSources.insert(child.id) } else { expandedSources.remove(child.id) }
                                        problem = ""
                                    }
                                ))
                                .disabled(!expandedSources.contains(child.id) && vm.project.camera.multiplane?.enabled == true &&
                                          roles.values.contains(where:{ $0.composited }) &&
                                          (vm.project.camera.multiplane?.photoDefocus?.iris == nil ||
                                           (!role.composited && !(CompositeMaskGraph.isRawProjectedRole(role) &&
                                               CompositeMaskGraph.isFreeProjectedVector(child)))))
                                .accessibilityIdentifier("composite.expandPixel." + child.id.uuidString)
                            }
                            if child.kind == .vector, let role = roles[child.id], role != .skip {
                                Toggle("排除描边 · " + child.name,isOn:Binding(
                                    get:{ fillSources.contains(child.id) },
                                    set:{ value in
                                        if value { fillSources.insert(child.id) } else { fillSources.remove(child.id) }
                                        problem = ""
                                    }
                                )).accessibilityIdentifier("composite.fillOnly." + child.id.uuidString)
                            }
                        }
                        Text("组轮廓取直接子层的原始并集；组合成取实际 Alpha，包含组透明度、子层眼睛、内部蒙版和子层特效，不取组外背景。多平面支持传统高斯或有限光圈景深；有限光圈下可外扩组合成来源，也可外扩同组直接子层的独立矢量。保存时检查接收栈。").font(.footnote)
                        Text("添加会显示来源；隐加、隐减只取透明度。重置会先清空累计蒙版，再添加当前来源。排除描边只采样填充，保留原画笔触；纯线稿会得到空蒙版。支持矢量和未变形 PNG，每个接收层含本层蒙版最多累计 8 个来源。")
                            .font(.footnote)
                    }
                }
                if stale { Text("工程已更改，请取消后重新打开。").foregroundStyle(.red) }
                else if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
            }
            .navigationTitle("联动组蒙版")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of:seed) { _,_ in problem = "" }
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("应用") { commit() }.disabled(stale || !changed)
                        .accessibilityIdentifier("composite.confirmMemberMask")
                }
            }
        }
    }

    private func mayChoose(_ role:MemberMask.Role,for child:Layer) -> Bool {
        if role == .skip { return true }
        if role.composited {
            return CompositeMaskGraph.eligibleGroup(child)
        }
        if role.silhouettes { return child.isolatedGroup == true }
        return child.kind == .vector || child.kind == .image
    }

    private func commit() {
        guard !stale && changed else { return }
        var next = vm.project
        do {
            if draft.target.memberMask != policy {
                try GroupCompositeEdit.routeMask(target:draft.target.id,policy:policy,in:&next)
            }
            if seed != nil, let addition {
                try GroupCompositeEdit.appendReceiver(addition,target:draft.target.id,in:&next)
            }
            vm.mutate(label:"联动组蒙版",coalesce:0) { $0 = next }
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}

private struct GroupMaskSplitDraft: Identifiable {
    let id = UUID()
    let target:UUID
    let epoch:UUID
    let revision:Int
    let members:[Layer]
}

private struct GroupMaskSplitSheet: View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let draft:GroupMaskSplitDraft
    @State private var exempt = Set<UUID>()
    @State private var problem = ""
    private var stale:Bool { draft.epoch != vm.documentEpoch || draft.revision != vm.revision }
    var body:some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("将接收蒙版",value:"\(draft.members.count - exempt.count) 层")
                    Text("整组原蒙版会移到未勾选的子层，保留对源画稿的引用。组透明度和混合不变。半透明交叠和虚化边缘可能改变。可一步撤销。")
                        .font(.footnote)
                }
                Section("例外 · 勾选后不改变该层") {
                    if !(2...64).contains(draft.members.count) {
                        Text("该操作需要 2–64 个直接子层。")
                    } else {
                        ForEach(draft.members) { child in
                            Toggle(child.name,isOn:Binding(get:{ exempt.contains(child.id) },set:{ flag in
                                if flag { exempt.insert(child.id) } else { exempt.remove(child.id) }
                                problem = ""
                            }))
                        }
                    }
                }
                if stale { Text("工程已更改，请取消后重新打开。").foregroundStyle(.red) }
                else if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
            }
            .navigationTitle("分发组蒙版")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("确认分发") { commit() }
                        .disabled(stale || exempt.isEmpty || exempt.count>=draft.members.count)
                        .accessibilityIdentifier("composite.confirmSplit")
                }
            }
        }
    }

    private func commit() {
        guard !stale else { return }
        var next = vm.project
        do {
            try GroupCompositeEdit.distributeMask(target:draft.target,exempt:Array(exempt),in:&next)
            vm.mutate(label:"分发组蒙版",coalesce:0) { $0 = next }
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}

struct ComposePickedButton: View {
    @EnvironmentObject private var vm:AppModel
    let members:[UUID]
    let done:()->Void
    @State private var show=false
    @State private var name=""
    @State private var epoch:UUID?
    @State private var selection:[UUID]=[]
    var body:some View {
        Button {
            vm.pause()
            var number=1
            let used=Set(vm.project.layers.map(\.name))
            while used.contains("合成组 \(number)") { number += 1 }
            name="合成组 \(number)"
            selection=members;epoch=vm.documentEpoch
            show=true
        } label: {
            Image(systemName:"folder.badge.plus").frame(width:32,height:32)
        }
        .accessibilityIdentifier("composite.create")
        .accessibilityLabel("创建隔离组")
        .disabled(members.count<2)
        .alert("创建隔离组",isPresented:$show) {
            TextField("组名",text:$name)
            Button("创建") {
                guard epoch==vm.documentEpoch, selection==members else {
                    vm.showToast("选择或工程有变化，请重新建组。",error:true);return
                }
                do {
                    try vm.createComposite(name:name,members:selection)
                    done()
                } catch { vm.showToast(error.localizedDescription,error:true) }
            }
            Button("取消",role:.cancel) { }
        } message:{
            Text("选中的同级图层将移到最前一个选中图层的位置，保留原动画。")
        }
    }
}
