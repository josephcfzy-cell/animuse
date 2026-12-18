import SwiftUI

struct PropertiesPanel: View {
    @EnvironmentObject var vm: AppModel
    @State private var name = ""
    @State private var boneProp: BoneProperty = .rotation
    @State private var layerProp: LayerProperty = .opacity
    @State private var selectedKeyID: UUID?
    @State private var textContent = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                MultiplaneControls()
                if let b = vm.selectedBone {
                    boneEditor(b)
                } else if let l = vm.selectedLayer {
                    layerEditor(l)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Label2(text: "没有选中任何东西")
                        Text("在画布上点一根骨骼，或在「图层 / 骨骼」面板里选一行。这里会显示对应的属性与关键帧。")
                            .font(.footnote).foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                }
            }
            .padding(12)
        }
        .onAppear { name = vm.selectedBone?.name ?? vm.selectedLayer?.name ?? "" }
        .onChange(of: vm.selection) { _, _ in
            name = vm.selectedBone?.name ?? vm.selectedLayer?.name ?? ""
            textContent = vm.selectedLayer?.text?.text ?? ""
            selectedKeyID = nil
        }
    }

    // MARK: Bone

    private func boneEditor(_ b: Bone) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "bone").foregroundStyle(Theme.bone(b.colorHex))
                TextField("骨骼名称", text: $name).textFieldStyle(.roundedBorder).onSubmit { vm.renameSelected(name) }
                Button("改名") { vm.renameSelected(name) }.font(.caption).buttonStyle(.bordered)
            }
            ForEach(BoneProperty.allCases) { prop in
                let value = b.anim[prop].value(at: vm.currentTime)
                let hasKey = b.anim[prop].key(at: vm.currentTime) != nil
                HStack(spacing: 10) {
                    Text(prop.title).font(.caption).foregroundStyle(Theme.secondary).frame(width: 56, alignment: .leading)
                    Slider(value: Binding(get: { value }, set: { vm.setBoneValue(b.id, prop, $0) }), in: prop.range)
                    Text(prop == .rotation || prop == .x || prop == .y ? String(format: "%.1f", value) : String(format: "%.2f", value))
                        .font(.caption.monospacedDigit()).frame(width: 48, alignment: .trailing)
                    Button {
                        if let k = b.anim[prop].key(at: vm.currentTime) { vm.removeKey(prop, k.id) }
                    } label: {
                        Image(systemName: hasKey ? "key.fill" : "key").font(.caption).frame(width: 24)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(hasKey ? Theme.accent : Theme.secondary)
                    .disabled(!hasKey)
                }
            }
            Divider2()
            HStack {
                let hasLimit = b.constraints != nil
                Toggle(isOn: Binding(get: { hasLimit }, set: { on in vm.setConstraint(bone: b, minDeg: on ? Double(-45) : nil, maxDeg: on ? Double(45) : nil) })) {
                    Label("角度限制", systemImage: "gauge.with.needle").font(.caption)
                }
                .toggleStyle(.button).tint(hasLimit ? Theme.accent : Theme.secondary)
                if let c = b.constraints {
                    miniSlider("最小", value: Binding(get: { c.minDeg }, set: { v in vm.setConstraintMin(bone: b, value: v) }), range: ClosedRange(uncheckedBounds: (-180, 180)), suffix: "°")
                    miniSlider("最大", value: Binding(get: { c.maxDeg }, set: { v in vm.setConstraintMax(bone: b, value: v) }), range: ClosedRange(uncheckedBounds: (-180, 180)), suffix: "°")
                }
            }
            if !b.isIKTarget && !vm.project.linkedSceneList.contains(where:{ $0.bones.values.contains(b.id) }) {
                Toggle("自动挤压拉伸",isOn:Binding(get:{ b.squashStretch != nil },set:{ on in
                    setSquashStretch(b.id,strength:on ? 1 : nil)
                }))
                .font(.caption)
                .accessibilityIdentifier("bone.squashStretch.toggle")
                if let strength = b.squashStretch {
                    let choices = Set([0.25, 0.5, 0.75, 1, strength]).sorted()
                    Picker("宽度补偿",selection:Binding(get:{ strength },set:{ setSquashStretch(b.id,strength:$0) })) {
                        ForEach(choices,id:\.self) { amount in
                            Text(amount.formatted(.percent.precision(.fractionLength(0...1)))).tag(amount)
                        }
                    }
                    .pickerStyle(.menu).font(.caption)
                    .accessibilityIdentifier("bone.squashStretch.strength")
                    Text("缩放 X 改长短，Y 宽度自动补偿。可继续修 Y；不会拉长 IK 链。")
                        .font(.caption2).foregroundStyle(Theme.secondary)
                }
            }
            Divider2()
            Picker("关键帧轨道", selection: $boneProp) {
                ForEach(BoneProperty.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            keyList(b.anim[boneProp].keys, selectedID: selectedKeyID, pps: nil) { id in
                selectedKeyID = id
            } delete: { id in
                vm.removeKey(boneProp, id)
            } easing: { id, e in
                vm.setKeyEasing(boneProp, bone: b.id, keyID: id, easing: e)
            }
        }
    }

    private func setSquashStretch(_ bone: UUID, strength: Double?) {
        do { try vm.applyChainEdit(.squashStretch(bone:bone,strength:strength)) }
        catch { vm.showToast(error.localizedDescription,error:true) }
    }

    // MARK: Layer

    private func layerEditor(_ l: Layer) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: l.kind == .switchLayer ? "arrow.triangle.2.circlepath" : "square.3.layers.3d").foregroundStyle(Theme.blue)
                TextField("图层名称", text: $name).textFieldStyle(.roundedBorder).onSubmit { vm.renameSelected(name) }
                Button("改名") { vm.renameSelected(name) }.font(.caption).buttonStyle(.bordered)
            }
            Toggle("显示", isOn: Binding(get: { l.visible }, set: { _ in vm.toggleLayerVisibility(l.id) }))
            if l.kind == .group && l.stageLane == nil {
                GroupCompositeControls(layer:l).id(l.id)
            }
            if (l.kind == .image || (l.kind == .vector && l.art?.isEmpty == false)), l.jointPatch == nil {
                CurverButton(layer:l).id("curver-" + l.id.uuidString)
                WarpCageButton(layer:l).id("warpCage-" + l.id.uuidString)
            }
            if l.kind == .vector, l.art?.isEmpty == false {
                if CurveParticles.simple(l), CurveParticles.path(l,time:0) != nil {
                    ParticleBankLauncher(guide:l.id).id(l.id)
                }
                PaintStyleButton(layer: l).id("paint-" + l.id.uuidString)
                InkStrokeControls(layer: l).id("ink-" + l.id.uuidString)
                LiquidShapeControls(layer: l).id("liquid-" + l.id.uuidString)
                PointRigButton(layer:l).id("pointRig-" + l.id.uuidString)
                PointAnimationControls(layer: l).id(l.id)
            }
            if l.kind == .text, let spec = l.text {
                Divider2()
                Label2(text: "文字内容")
                HStack {
                    TextField("文字", text: $textContent, axis: .vertical).lineLimit(1...3).textFieldStyle(.roundedBorder)
                        .onAppear { textContent = spec.text }
                        .onSubmit { vm.setTextContent(textContent) }
                    Button("应用") { vm.setTextContent(textContent) }.font(.caption).buttonStyle(.bordered)
                }
                HStack(spacing: 10) {
                    Label2(text: "字距")
                    Slider(value: Binding(get: { spec.tracking }, set: { vm.setTextStyle(tracking: $0) }), in: -0.05...0.3)
                    Text(String(format: "%.2f", spec.tracking)).font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondary).frame(width: 36)
                }
                HStack(spacing: 10) {
                    Label2(text: "描边宽")
                    Slider(value: Binding(get: { spec.strokeWidth }, set: { vm.setTextStyle(strokeWidth: $0) }), in: 0...0.2)
                    Text(String(format: "%.2f", spec.strokeWidth)).font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondary).frame(width: 36)
                    Toggle("粗", isOn: Binding(get: { spec.bold }, set: { vm.setTextStyle(bold: $0) })).toggleStyle(.button).tint(spec.bold ? Theme.accent : Theme.secondary)
                    Toggle("斜", isOn: Binding(get: { spec.italic }, set: { vm.setTextStyle(italic: $0) })).toggleStyle(.button).tint(spec.italic ? Theme.accent : Theme.secondary)
                        .accessibilityIdentifier("text.italic")
                }
                HStack(spacing: 10) {
                    Label2(text: "字体")
                    TextField("系统字体或字体族名", text: Binding(get: { spec.fontFamily }, set: { vm.setTextStyle(fontFamily: $0) }))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("text.fontFamily")
                }
                HStack(spacing: 10) {
                    Label2(text: "文本框宽")
                    Slider(value: Binding(get: { spec.boxWidth }, set: { vm.setTextStyle(boxWidth: $0) }), in: 0...1200, step: 20)
                    Text(spec.boxWidth > 0 ? "\(Int(spec.boxWidth))" : "不换行").font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondary).frame(width: 48)
                    Picker("", selection: Binding(get: { spec.alignment }, set: { vm.setTextStyle(alignment: $0) })) {
                        Text("左").tag("leading"); Text("中").tag("center"); Text("右").tag("trailing")
                    }.pickerStyle(.segmented).frame(width: 120)
                }
            }
            if l.kind == .particle, let ps = l.particle {
                Divider2()
                if let bank = l.parentID, let curve = ps.curve {
                    ParticleTimingControls(group:bank,initial:curve.recipe)
                        .id(l.id)
                } else {
                    HStack {
                        Label2(text: "粒子数量")
                        Stepper("\(ps.count)", value: Binding(get: { ps.count }, set: { vm.setParticleCount($0) }), in: 1...160)
                        Spacer()
                        Label2(text: "速度 \(Int(ps.drift.y))/s")
                    }
                }
                if CompositeMaskGraph.eligibleParticle(l), vm.project.camera.multiplane?.enabled != true {
                    HStack {
                        Label2(text:"组合成蒙版")
                        Spacer()
                        MaskStackMenu(layer:l).id(l.id)
                    }
                }
            }
            if l.isRenderable && l.kind != .particle {
                Divider2()
                HStack {
                    Label2(text: "混合")
                    Picker("", selection: Binding(get: { l.blendMode ?? .normal }, set: { vm.setBlend($0 == .normal ? nil : $0) })) {
                        ForEach(BlendMode.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }.pickerStyle(.menu)
                    Spacer()
                    Label2(text: "蒙版")
                    MaskStackMenu(layer:l).id(l.id)
                }
                Divider2()
                Label2(text: "外观效果")
                let e = l.effectSettings.sampled(at:vm.effectEditTime)
                LayerEffectKeys(settings:e,time:vm.effectEditTime)
                HStack(spacing: 8) {
                    Toggle(isOn: Binding(get: { e.shadow }, set: { v in vm.editEffects { $0.shadow = v } })) { Text("阴影").font(.caption) }.toggleStyle(.button).tint(e.shadow ? Theme.accent : Theme.secondary)
                    Toggle(isOn: Binding(get: { e.glow }, set: { v in vm.editEffects { $0.glow = v } })) { Text("发光").font(.caption) }.toggleStyle(.button).tint(e.glow ? Theme.accent : Theme.secondary)
                    Toggle(isOn: Binding(get: { e.outline }, set: { v in vm.editEffects { $0.outline = v } })) { Text("描边").font(.caption) }.toggleStyle(.button).tint(e.outline ? Theme.accent : Theme.secondary)
                    Toggle(isOn: Binding(get: { e.blur > 0 }, set: { v in vm.editEffects { $0.blur = v ? 6 : 0 } })) { Text("模糊").font(.caption) }.toggleStyle(.button).tint(e.blur > 0 ? Theme.accent : Theme.secondary)
                }
                LayerEffectTweaks(e:e)
                if e.glow {
                    HStack {
                        Label2(text: "发光色")
                        ColorPicker("", selection: Binding(get: { Color(hexString: e.glowColorHex) }, set: { c in vm.editEffects { $0.glowColorHex = c.hexString } }), supportsOpacity: true)
                        Spacer()
                        Label2(text: "半径")
                        Slider(value: Binding(get: { e.glowRadius }, set: { v in vm.editEffects { $0.glowRadius = v } }), in: 0.1...64)
                    }
                }
                if e.outline {
                    HStack {
                        Label2(text: "描边色")
                        ColorPicker("", selection: Binding(get: { Color(hexString: e.outlineColorHex) }, set: { c in vm.editEffects { $0.outlineColorHex = c.hexString } }), supportsOpacity: true)
                        Spacer()
                        Label2(text: "宽度")
                        Slider(value: Binding(get: { e.outlineWidth }, set: { v in vm.editEffects { $0.outlineWidth = v } }), in: 0.1...32)
                    }
                }
            }
            ForEach(LayerProperty.allCases) { prop in
                let value = l.anim[prop].value(at: vm.currentTime)
                let hasKey = l.anim[prop].key(at: vm.currentTime) != nil
                HStack(spacing: 10) {
                    Text(prop.title).font(.caption).foregroundStyle(Theme.secondary).frame(width: 56, alignment: .leading)
                    Slider(value: Binding(get: { value }, set: { v in
                        if prop == .opacity && l.isolatedGroup == true {
                            vm.setGroupComposite(id:l.id,isolated:true,blend:l.blendMode ?? .normal,opacity:v)
                        } else { vm.setLayerValue(l.id,prop,v) }
                    }), in: prop == .opacity ? 0...1 : prop == .rotation ? -180...180 : prop == .scaleX || prop == .scaleY ? 0.1...3 : -800...800)
                    Text(String(format: "%.2f", value)).font(.caption.monospacedDigit()).frame(width: 48, alignment: .trailing)
                    Button {
                        if let k = l.anim[prop].key(at: vm.currentTime) {
                            vm.mutate { p in if let i = p.layerIndex(l.id) { p.layers[i].anim[prop].remove(id: k.id) } }
                        }
                    } label: {
                        Image(systemName: hasKey ? "key.fill" : "key").font(.caption).frame(width: 24)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(hasKey ? Theme.accent : Theme.secondary)
                    .disabled(!hasKey)
                }
            }
            if l.kind == .switchLayer {
                Divider2()
                Label2(text: "当前显示的子图层")
                Picker("子图层", selection: Binding(get: { Int(l.anim.switchIndex.value(at: vm.currentTime)) }, set: { vm.setSwitchIndex(l.id, $0) })) {
                    ForEach(Array(l.childIDs.enumerated()), id: \.offset) { i, id in
                        Text(vm.project.layer(id)?.name ?? "child \(i)").tag(i)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(l.anim.switchIndex.isMuted)
                if l.switchChildInterpolation == true || VectorSwitchInterpolation.available(l,in:vm.project) {
                    Toggle("子画稿轮廓补间", isOn: Binding(
                        get: { l.switchChildInterpolation == true },
                        set: { vm.setSwitchChildInterpolation(l.id,enabled:$0) }
                    ))
                    .accessibilityIdentifier("layer.switch.vectorInterpolation")
                    Text("相邻兼容矢量画稿的轮廓在切换键之间平滑变形；不兼容画稿仍保持到下一键。")
                        .font(.caption).foregroundStyle(Theme.secondary)
                }
                if l.anim.switchIndex.isMuted {
                    Button("正在显示默认画稿 · 恢复换画通道") { vm.setTimelineMute(false,row:.switchLayer(l.id)) }
                        .accessibilityIdentifier("layer.switch.unmute")
                }
            }
            if l.hasPointRig {
                Label2(text: "此层使用逐点绑定。请在上方「逐点绑定／柔性骨组」里调整，避免替换已有锚点的骨骼。")
                Button("重置图层动画") { vm.resetLayerAnimation(l.id) }.font(.caption).buttonStyle(.bordered)
            } else if l.isRenderable {
                Divider2()
                HStack {
                    Label2(text: "绑定骨骼（最多 4 根）")
                    Spacer()
                    if l.boundBoneIDs.count > 1 {
                        Picker("", selection: Binding(get: { l.bindingMode }, set: { vm.setBindingMode($0) })) {
                            Text("刚性").tag(BindingMode.rigid)
                            Text("平滑").tag(BindingMode.smooth)
                        }
                        .pickerStyle(.segmented).frame(width: 140)
                    }
                }
                ForEach(vm.project.orderedBones) { b in
                    let bound = l.boundBoneIDs.contains(b.id)
                    Button { vm.toggleBinding(layer: l.id, bone: b.id) } label: {
                        HStack(spacing: 8) {
                            Circle().fill(Theme.bone(b.colorHex)).frame(width: 10, height: 10)
                            Text(b.name).font(.caption).foregroundStyle(Theme.text)
                            Spacer()
                            Image(systemName: bound ? "checkmark.circle.fill" : "circle").foregroundStyle(bound ? Theme.green : Theme.secondary)
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                HStack {
                    Button("重置图层动画") { vm.resetLayerAnimation(l.id) }.font(.caption).buttonStyle(.bordered)
                    Button { vm.autoBindSelected() } label: { Label("自动绑骨", systemImage: "wand.and.stars") }.font(.caption).buttonStyle(.bordered).tint(Theme.green)
                    Menu {
                        Button("平滑权重（模糊边界）") { vm.smoothWeights() }
                        Button("左右镜像权重") { vm.mirrorWeights() }
                        Button("重置为自动权重") { vm.resetWeightsAll() }
                    } label: { Label("权重", systemImage: "paintpalette") }.font(.caption).buttonStyle(.bordered)
                }
            }
        }
    }

    // MARK: Key list

    private func keyList(_ keys: [Keyframe], selectedID: UUID?, pps: Double?, select: @escaping (UUID) -> Void,
                         delete: @escaping (UUID) -> Void, easing: @escaping (UUID, Easing) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label2(text: "关键帧 (\(keys.count))")
            if keys.isEmpty {
                Label2(text: "拖动滑块或在画布上拖动骨骼即可在当前时间写入关键帧。")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(keys) { k in
                            Button { select(k.id) } label: {
                                Text(String(format: "%.2fs", k.time))
                                    .font(.caption.monospacedDigit())
                                    .padding(.horizontal, 8).padding(.vertical, 5)
                                    .background(selectedID == k.id ? Theme.accent : Theme.card, in: Capsule())
                                    .foregroundStyle(selectedID == k.id ? .black : Theme.text)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if let id = validSelection(keys, selectedID), let k = keys.first(where: { $0.id == id }) {
                    HStack {
                        Picker("缓动", selection: Binding(get: { k.easing }, set: { easing(k.id, $0) })) {
                            ForEach(Easing.allCases, id: \.self) { Text($0.displayName).tag($0) }
                        }
                        .pickerStyle(.menu)
                        Spacer()
                        Button(role: .destructive) { delete(k.id); selectedKeyID = nil } label: { Image(systemName: "trash") }
                            .buttonStyle(.bordered)
                    }
                    if k.easing == .bezier {
                        CurveEditor(cp1: k.cp1 ?? Vec2(0.42, 0), cp2: k.cp2 ?? Vec2(0.58, 1)) { cp1, cp2 in
                            if case .bone(let bid) = vm.selection { vm.setKeyBezier(bone: bid, key: boneProp, keyID: k.id, cp1: cp1, cp2: cp2) }
                        }
                    }
                }
            }
        }
    }

    private func miniSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, suffix: String) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(Theme.secondary)
            Slider(value: value, in: range)
            Text("\(Int(value.wrappedValue))\(suffix)").font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondary).frame(width: 40, alignment: .trailing)
        }
    }

    private func validSelection(_ keys: [Keyframe], _ id: UUID?) -> UUID? {
        guard let id, keys.contains(where: { $0.id == id }) else { return nil }
        return id
    }
}

/// Dedicated effect rails stay separate from vector stroke and shutter controls.
private struct LayerEffectKeys:View {
    @EnvironmentObject var vm:AppModel
    let settings:LayerEffects
    let time:Double
    var body:some View {
        HStack(spacing:8) {
            ForEach(LayerEffects.Slot.allCases,id:\.self) { slot in
                let keys = settings.keys?.filter { $0.slot == slot } ?? []
                let current = settings.key(slot,at:time)
                Menu {
                    ForEach(LayerEffects.Segment.allCases,id:\.self) { mode in
                        Button {
                            vm.recordEffect(slot,mode:mode)
                        } label: {
                            Label((current == nil ? "在此帧打键 · " : "出段 · ") + mode.label,
                                  systemImage:current?.mode == mode ? "checkmark" : "diamond")
                        }
                    }
                    if let first = keys.last(where:{ $0.time < time - LayerEffects.epsilon }) {
                        Button("上一个键") { vm.pause(); vm.scrub(to:first.time) }
                    }
                    if let next = keys.first(where:{ $0.time > time + LayerEffects.epsilon }) {
                        Button("下一个键") { vm.pause(); vm.scrub(to:next.time) }
                    }
                    if current != nil {
                        Button("删除此键",role:.destructive) { vm.recordEffect(slot,mode:.linear,remove:true) }
                    }
                } label: {
                    Label("\(slot.label) \(keys.count)",systemImage:current == nil ? "diamond" : "diamond.fill")
                        .font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                }
                .accessibilityIdentifier("layer.effect." + slot.rawValue)
            }
        }
        Text("先在效果菜单打键，再移动时间线调参数。仅已打键的效果自动记录到当前帧。")
            .font(.caption2).foregroundStyle(Theme.secondary)
    }
}

private struct LayerEffectTweaks:View {
    @EnvironmentObject var vm:AppModel
    let e:LayerEffects
    private func scalar(_ title:String,_ key:WritableKeyPath<LayerEffects,Double>,
                        _ range:ClosedRange<Double>) -> some View {
        HStack {
            Label2(text:title)
            Slider(value:Binding(get:{ e[keyPath:key] },set:{ value in
                vm.editEffects { $0[keyPath:key] = value }
            }),in:range)
            Text(String(format:"%.1f",e[keyPath:key])).font(.caption2.monospacedDigit()).frame(width:44)
        }
    }
    var body:some View {
        if e.shadow {
            HStack {
                Label2(text:"阴影色")
                ColorPicker("",selection:Binding(get:{ Color(hexString:e.shadowColorHex) },set:{ color in
                    vm.editEffects { $0.shadowColorHex = color.hexString }
                }),supportsOpacity:true).labelsHidden()
                scalar("柔化",\.shadowBlur,0...64)
            }
            scalar("水平偏移",\.shadowOffset.x,-128...128)
            scalar("垂直偏移",\.shadowOffset.y,-128...128)
        }
        if e.blur > 0 { scalar("模糊半径",\.blur,0.1...64) }
    }
}

/// The copy count belongs to the entire bank, never to one sprite alone.
/// Commit all controls through one validation/undo step.
private struct ParticleTimingControls: View {
    @EnvironmentObject var vm: AppModel
    let group:UUID
    let initial:CurveParticles.Recipe
    @State private var recipe:CurveParticles.Recipe

    init(group:UUID,initial:CurveParticles.Recipe) {
        self.group = group
        self.initial = initial
        _recipe = State(initialValue:initial)
    }

    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Text("曲线粒子 · 整组设置").font(.caption.bold())
            Stepper("总数 \(recipe.total)",value:$recipe.total,in:1...160)
            Stepper("每 \(recipe.interval) 帧更新",value:$recipe.interval,in:1...Int(Int32.max))
            Stepper("逐粒错开 \(recipe.shift) 帧",value:$recipe.shift,in:-432000...432000)
            Toggle("沿曲线转向",isOn:$recipe.tangent)
            Toggle("按图层顺序",isOn:$recipe.ordered)
            if !recipe.ordered { Stepper("随机种子 \(recipe.seed)",value:$recipe.seed,in:0...Int(Int32.max)) }
            Button("应用到整组") { vm.setCurveRecipe(group,recipe:recipe) }
                .disabled(initial == recipe)
            Text("可编辑组内的引导线副本和素材变换键。正错帧延后，负错帧提前。")
                .font(.caption2).foregroundStyle(Theme.secondary)
        }
        .font(.caption)
        .onChange(of:initial) { _, value in recipe = value }
    }
}

/// Only advertised for a usable guide. Keep the choices collapsed in the
/// normal drawing inspector, and revalidate current IDs at commit time.
private struct ParticleBankLauncher: View {
    @EnvironmentObject var vm: AppModel
    let guide:UUID
    @State private var selection = Set<UUID>()
    @State private var recipe = CurveParticles.Recipe(total:12,ordered:true,shift:0,interval:1,tangent:true)

    var body:some View {
        DisclosureGroup("沿曲线发射粒子") {
            VStack(alignment:.leading,spacing:8) {
                Text("选取 1–8 个独立矢量层。将复制引导线和素材，不改变原图层。").foregroundStyle(Theme.secondary)
                Menu("选择素材（已选 \(selection.count)）") {
                    ForEach(vm.project.sortedLayers.filter { $0.id != guide && CurveParticles.simple($0) && !$0.hasPointKeys }) { item in
                        Button {
                            if selection.contains(item.id) { selection.remove(item.id) }
                            else if selection.count < 8 { selection.insert(item.id) }
                        } label: {
                            Label(item.name,systemImage:selection.contains(item.id) ? "checkmark.circle.fill" : "circle")
                        }
                    }
                    Button("清空选择") { selection.removeAll() }
                }
                Stepper("粒子数 \(recipe.total)",value:$recipe.total,in:1...160)
                Toggle("沿曲线转向",isOn:$recipe.tangent)
                Toggle("按图层顺序",isOn:$recipe.ordered)
                Button("建立粒子组") { vm.createCurveBank(guide:guide,artwork:Array(selection),recipe:recipe) }
                    .disabled(selection.isEmpty || selection.count > recipe.total)
            }
        }.font(.caption)
    }
}
