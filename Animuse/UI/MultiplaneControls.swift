import SwiftUI

/// Camera controls stay accessible with no selection; a selected layer or group
/// adds distance, one-tap focus and a non-destructive rack-focus shortcut.
struct MultiplaneControls: View {
    @EnvironmentObject private var vm: AppModel
    @State private var expanded = false
    @State private var showSubjectCamera = false

    private var enabled: Bool { vm.project.camera.multiplane?.enabled == true }
    private var lens: MultiplaneCamera { vm.project.camera.multiplane ?? MultiplaneCamera() }

    private var focusReading: Double {
        if vm.project.camera.smartChannels?.contains(where:{ $0.property == .cameraFocus }) == true,
           let focus = vm.pose.depthPlanes?.focus { return focus }
        return lens.focusDistance(at:vm.currentTime)
    }
    private var smartProperties: [SmartProperty] {
        guard let tracks = vm.project.camera.smartChannels else { return [] }
        let keys = Set(tracks.map(\.property))
        return SmartProperty.allCases.filter { keys.contains($0) && $0.optic != nil }
    }
    @ViewBuilder private var lensMeter: some View {
        let properties = smartProperties
        if !properties.isEmpty, let active = vm.pose.depthPlanes?.resolvedLens {
            DisclosureGroup("智能骨 · 合成镜头") {
                VStack(alignment:.leading,spacing:5) {
                    Text("面板编辑原始值，以下显示叠加智能骨后的当前值。")
                        .foregroundStyle(.secondary)
                    ForEach(properties,id:\.self) { property in
                        if let optic = property.optic {
                            if let v = optic.value(in:active,at:vm.currentTime) {
                                LabeledContent(optic.title,value:String(format:"%.4g",v) + optic.unit)
                            } else {
                                LabeledContent(optic.title,value:"当前模式暂停")
                            }
                        }
                    }
                }.font(.caption.monospacedDigit())
            }.accessibilityIdentifier("depth.smartChannels")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                expanded.toggle()
            } label: {
                HStack {
                    Label("多平面与景深", systemImage: "camera.aperture")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text(enabled ? metres(focusReading) : "关闭")
                        .font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption).foregroundStyle(Theme.accent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("多平面与景深")
            .accessibilityValue(expanded ? "已展开" : "已收起")
            .accessibilityIdentifier("depth.inspector")
            if expanded {
                detail
            }
        }
        .tint(Theme.accent)
        .padding(10)
        .animuseGlass(cornerRadius: 16)
        .sheet(isPresented:$showSubjectCamera) { SubjectCameraSheet().environmentObject(vm) }
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button("主体跟随…") { vm.pause();showSubjectCamera=true }
                .accessibilityIdentifier("subjectCamera.open")
            FilmExposureControl()
            Divider2()
            Toggle("启用多平面", isOn: Binding(get: { enabled }, set: {
                apply(.enable($0), "切换多平面")
            }))
            .accessibilityIdentifier("depth.enable")
            if enabled {
                if let layer = vm.selectedLayer {
                    placement(layer)
                } else {
                    Text("在图层面板选中图层或组，就可以调整它到镜头的距离。")
                        .foregroundStyle(Theme.secondary)
                }
                Divider2()
                Toggle("按真实距离排序", isOn: Binding(get: { lens.trueDistanceSort == true }, set: {
                    apply(.sortByDistance($0), "多平面排序方式")
                }))
                .accessibilityIdentifier("depth.trueDistanceSort")
                if lens.trueDistanceSort == true {
                    Text("按相机到图层原点的三维距离从远到近绘制。合成组在组内排序，不改变对焦距离。")
                        .foregroundStyle(Theme.secondary)
                }
                lensMeter
                PerspectiveControls()
                PhotographicDepthControl()
                Divider2()
                camera
                if !vm.project.isPerspectiveCamera {
                    Text(lens.photoDefocus == nil
                         ? "10 米为原尺寸，远层先画。同距离按图层顺序叠放。透视设为 0 可保留构图，光圈设为 0 可关闭虚化。"
                         : "摄影景深与透视强度独立。修改光圈或对焦距离可改变离焦，不会重新构图。")
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        .font(.caption)
        .padding(.top, 8)
    }

    private func metres(_ value: Double) -> String { String(format: "%.1f 米", value) }

    private func apply(_ change: MultiplaneEdit, _ label: String, slider: Bool = false) {
        if vm.isPlaying { vm.pause() }
        let t = vm.currentTime
        vm.mutate(label: label, coalesce: slider ? 0.6 : 0) { change.apply(to: &$0, at: t) }
    }

    /// Logarithmic travel gives much finer control at close focus.
    private func distanceSlider(_ title: String, _ d: Double, _ id: String,
                                set: @escaping (Double) -> Void) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(metres(d)).monospacedDigit()
            }
            Slider(value: Binding(get: { log(d) }, set: { set((exp($0) * 10).rounded() / 10) }),
                   in: log(2.0)...log(100.0))
                .accessibilityIdentifier(id)
                .accessibilityLabel(title)
                .accessibilityValue(metres(d))
        }
    }

    @State private var travelFrames = 24
    @State private var travelMetres = 6.0

    /// A single undo step owns the initial pair or whole-track removal. Never use an inherited or static
    /// slider adjustment to destroy this track.
    private func editTravel(_ layer:Layer, first:Int, last:Int, removing:Bool) {
        vm.pause()
        var next = vm.project
        guard vm.selectedLayer?.id == layer.id, next.layer(layer.id)?.planeTravel == layer.planeTravel else {
            vm.showToast("图层或纵深轨已变化，请重新选择。",error:true)
            return
        }
        do {
            if removing {
                try PlaneTravelEdit.remove(layer.id,in:&next)
            } else {
                try PlaneTravelEdit.write(layer.id,first:first,last:last,destination:travelMetres,in:&next)
            }
            vm.mutate(label:removing ? "移除图层纵深" : "写入图层纵深",coalesce:0) { $0 = next }
        } catch { vm.showToast(error.localizedDescription,error:true) }
    }

    private func editStop(_ layer:Layer, _ z:Track, frame:Int, change:PlaneTravelEdit.StopChange) {
        vm.pause()
        var next = vm.project
        guard vm.selectedLayer?.id == layer.id, next.layer(layer.id)?.planeTravel == z else {
            vm.showToast("图层或纵深轨已变化，请重新选择。",error:true)
            return
        }
        do {
            try PlaneTravelEdit.edit(layer.id,frame:frame,change:change,in:&next)
            vm.mutate(label:"编辑纵深键",coalesce:0) { $0 = next }
        } catch { vm.showToast(error.localizedDescription,error:true) }
    }

    @ViewBuilder private func stopEditor(_ layer:Layer, _ z:Track) -> some View {
        let clock = vm.project.frameClock
        let frame = Int(exactly:(vm.currentTime*clock.rate).rounded()) ?? -1
        let n = clock.count(seconds:vm.project.duration) ?? 0
        if frame >= 0 && frame < n, let first = z.keys.first {
            let t = clock.seconds(frame)
            if t <= first.time {
                Text("首键固定为原距离。将播放头移到首键之后可添加或修改纵深键。")
            } else {
                let found = z.keys.first { $0.time == t }
                DisclosureGroup("编辑纵深键 · 第 \(frame) 帧") {
                    VStack(alignment:.leading,spacing:6) {
                        let distance = z.value(at:t)
                        Text("当前 \(distance) m · 分段线性，末键后保持")
                        distanceSlider("新距离",travelMetres,"depth.travel.stop.distance") { travelMetres = $0 }
                        if found != nil {
                            Button("修改第 \(frame) 帧距离") {
                                editStop(layer,z,frame:frame,change:.update(travelMetres))
                            }.accessibilityIdentifier("depth.travel.stop.update")
                                .disabled(abs(distance-travelMetres) <= 1e-7)
                            Button("删除第 \(frame) 帧纵深键",role:.destructive) {
                                editStop(layer,z,frame:frame,change:.remove)
                            }.accessibilityIdentifier("depth.travel.stop.remove")
                                .disabled(z.keys.count <= 2)
                        } else {
                            Button("在第 \(frame) 帧添加纵深键") {
                                editStop(layer,z,frame:frame,change:.insert(travelMetres))
                            }.accessibilityIdentifier("depth.travel.stop.insert")
                                .disabled(z.keys.count >= PlaneTravelEdit.keyLimit)
                        }
                    }
                }
            }
        }
    }

    private func stopLabel(_ key:Keyframe) -> String {
        let clock = vm.project.frameClock
        if let f = Int(exactly:(key.time * clock.rate).rounded()), clock.seconds(f) == key.time {
            return "第 \(f) 帧 · \(key.value) m"
        }
        return "\(key.time) s · \(key.value) m"
    }

    @ViewBuilder private func travelControl(_ layer:Layer) -> some View {
        if let z = layer.planeTravel {
            VStack(alignment:.leading) {
                Text("图层纵深 · \(z.keys.count)/\(PlaneTravelEdit.keyLimit) 键").foregroundStyle(Theme.secondary)
                stopEditor(layer,z)
                ForEach(z.keys) { key in
                    Button(stopLabel(key)) { vm.pause(); vm.scrub(to:key.time); travelMetres = key.value }
                        .disabled(key.time > vm.project.duration)
                }
                Button("移除图层纵深并恢复原距离") {
                    editTravel(layer,first:0,last:0,removing:true)
                }.accessibilityIdentifier("depth.travel.remove")
            }
        } else if PlaneTravelEdit.canHost(layer,in:vm.project) {
            let first = Int(exactly:(vm.currentTime * vm.project.frameRate).rounded()) ?? 0
            let count = vm.project.frameClock.count(seconds:vm.project.duration) ?? 0
            if first >= 0 && first < count - 1 {
                let remaining = count - 1 - first
                let length = min(remaining,travelFrames)
                DisclosureGroup("图层纵深 · 写入两帧") {
                    VStack(alignment:.leading,spacing:6) {
                        Stepper("从第 \(first) 帧到第 \(first+length) 帧",
                            value:Binding(get:{ length },set:{ travelFrames = $0 }),in:1...remaining)
                            .accessibilityIdentifier("depth.travel.frames")
                        distanceSlider("终点",travelMetres,"depth.travel.target") { travelMetres = $0 }
                        Text("从当前静态距离线性移动，之前保持原距离，之后停在终点。帧号从 0 开始。")
                            .foregroundStyle(Theme.secondary)
                        Button("写入图层纵深") {
                            editTravel(layer,first:first,last:first+length,removing:false)
                        }.accessibilityIdentifier("depth.travel.write")
                    }
                }
            }
        }
    }

    private func placement(_ layer: Layer) -> some View {
        let d = vm.project.planeDistance(for:layer.id,at:vm.currentTime)
        let end = MultiplaneEdit.pullEnd(in: vm.project, at: vm.currentTime, to: d, layer:layer.id)
        let offset = MultiplaneEdit.focusOffset(in:vm.project,at:vm.currentTime,rotations:vm.pose.dialRotations)
        let base = MultiplaneEdit.focusBase(d,offset:offset)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(layer.name).lineLimit(1)
                Spacer()
                Button(layer.planeDistance == nil ? "已继承" : "恢复继承") {
                    apply(.place(layer.id, nil), "继承平面距离")
                }
                .disabled(layer.planeDistance == nil || layer.planeTravel != nil)
                .accessibilityIdentifier("depth.inherit")
            }
            distanceSlider(layer.isContainer ? "整组距离" : "图层距离", d, "depth.distance") {
                apply(.place(layer.id, $0), "平面距离 · " + layer.name, slider: true)
            }.disabled(layer.planeTravel != nil)
            travelControl(layer)
            HStack {
                Button("对焦此层") { if let base { apply(.focus(base), "对焦此层") } }
                    .disabled(base == nil || lens.focus.isMuted || lens.focus.modifier != nil || lens.focus.isDiscrete)
                    .accessibilityIdentifier("depth.focusLayer")
                Button(end.map { String(format: "%.2f 秒移焦", $0 - vm.currentTime) } ?? "移焦至此层") {
                    apply(.pull(layer.id), "移焦至此层")
                }
                .disabled(end == nil)
                .accessibilityIdentifier("depth.pull")
            }
            .buttonStyle(.bordered)
            if base == nil {
                Text("当前智能骨偏移使对焦距离超出镜头范围，请先减小拨杆偏移。")
                    .font(.caption).foregroundStyle(.orange)
            }
            if ChildPlaneOrder.editable(layer,in:vm.project) {
                Picker("组内排序", selection: Binding<ChildPlaneOrder?>(
                    get:{ layer.childPlaneOrder },
                    set:{ apply(.sortChildren(layer.id,$0), "组内排序 · " + layer.name) }
                )) {
                    Text("跟随工程").tag(nil as ChildPlaneOrder?)
                    ForEach(ChildPlaneOrder.allCases, id: \.rawValue) { mode in
                        Text(mode.title).tag(Optional(mode))
                    }
                }
                .accessibilityIdentifier("depth.childPlaneOrder")
            }
            if let metresToEye = vm.pose.depthPlanes?.originDistance(layer.id) {
                Text("相机至原点 · " + metres(metresToEye))
                    .monospacedDigit().foregroundStyle(Theme.secondary)
            }
            if let plane = vm.pose.depthPlanes?[layer.id] {
                Text(plane.pinhole != nil
                     ? String(format: "三维投影 · 虚化 σ %.1f px", plane.sigma)
                     : String(format: "投影 %.0f%% · 虚化 σ %.1f px", plane.magnification * 100, plane.sigma))
                    .monospacedDigit().foregroundStyle(Theme.secondary)
            }
        }
    }

    private var camera: some View {
        let keyed = MultiplaneEdit.key(in: lens, at: vm.currentTime) != nil
        let strength = MultiplaneCamera.safeAperture(lens.aperture)
        let perspective = MultiplaneCamera.safePerspective(lens.perspective)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("镜头 · " + vm.frameLabel).monospacedDigit()
                Spacer()
                Button {
                    apply(.toggleKey, keyed ? "删除焦点帧" : "写入焦点帧")
                } label: {
                    Label(keyed ? "删除焦点帧" : "写入焦点帧", systemImage: keyed ? "key.fill" : "key")
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("depth.key")
            }
            distanceSlider("对焦距离", lens.focusDistance(at: vm.currentTime), "depth.focus") {
                apply(.focus($0), "对焦距离", slider: true)
            }
            if !lens.focus.keys.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(lens.focus.keys) { key in
                            Button(String(format: "%.2fs · %.1fm", key.time, key.value)) {
                                vm.pause(); vm.scrub(to: key.time)
                            }
                            .buttonStyle(.bordered)
                            .tint(abs(key.time - vm.currentTime) < 1e-7 ? Theme.accent : Theme.blue)
                        }
                    }
                }
            }
            Text(lens.focus.isEmpty ? "写入第一帧后，调整对焦距离会自动加帧。" : "自动写入焦点帧 · 点时间跳转")
                .foregroundStyle(Theme.secondary)
            if lens.photoDefocus == nil {
                HStack {
                    Text("光圈强度")
                    Slider(value: Binding(get: { strength }, set: { apply(.aperture($0), "光圈强度", slider: true) }),
                           in: MultiplaneCamera.apertureRange, step: 0.5)
                    .accessibilityLabel("光圈强度")
                    .accessibilityIdentifier("depth.aperture")
                    Text(String(format: "%.1f", strength)).monospacedDigit()
                }
            }
            if !vm.project.isPerspectiveCamera {
                HStack {
                    Text("透视强度")
                    Slider(value: Binding(get: { perspective }, set: { apply(.perspective($0), "透视强度", slider: true) }),
                           in: 0...1, step: 0.01)
                    .accessibilityLabel("透视强度")
                    .accessibilityIdentifier("depth.perspective")
                    Text(String(format: "%.0f%%", perspective * 100)).monospacedDigit()
                }
            }
        }
    }
}

/// Shares the same validated edits as scripted production. Disabling the
/// lens preserves both the optical tracks and the original flat perspective.
private struct PerspectiveControls: View {
    @EnvironmentObject private var vm: AppModel
    @State private var channel: Camera3DEdit.Channel = .orbitYaw
    @State private var confirmReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Toggle("三维摄影机", isOn: Binding(get: { vm.project.isPerspectiveCamera }, set: {
                apply(.enable($0), "切换三维摄影机")
            }))
            .accessibilityIdentifier("camera3D.enable")
            if vm.project.isPerspectiveCamera, let rig = vm.project.camera.multiplane?.camera3D {
                optics(rig)
                HStack {
                    Button("记录整个镜头") { vm.freezeTimeline(.camera) }
                        .accessibilityIdentifier("camera3D.freeze")
                    Spacer()
                    Button("重置三维", role: .destructive) { confirmReset = true }
                }
                .buttonStyle(.bordered)
                .confirmationDialog("清除全部三维镜头关键帧？X、Y、变焦和焦点不变。",
                                    isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("清除并退出三维", role: .destructive) { apply(.reset, "重置三维摄影机") }
                    Button("取消", role: .cancel) { }
                }
                Text("滑动即写帧。先记录起点，再移到终点调整。环绕中心位于 Z=10 米，推轨正值向前。60° 保持原构图。")
                    .foregroundStyle(Theme.secondary)
                Text("点选画面中的图层。要绘制或操作骨骼，请暂时关闭三维摄影机。")
                    .foregroundStyle(Theme.secondary)
            }
        }
    }

    private func apply(_ edit: Camera3DEdit, _ title: String, slider: Bool = false) {
        if vm.isPlaying { vm.pause() }
        var draft = vm.project
        do {
            try edit.apply(to: &draft, at: vm.currentTime)
            if draft.camera != vm.project.camera {
                vm.mutate(label: title, coalesce: slider ? 0.6 : 0) { $0.camera = draft.camera }
            }
        } catch { vm.showToast(error.localizedDescription, error: true) }
    }

    private func optics(_ rig: Camera3D) -> some View {
        let track = rig.track(channel)
        let value = rig.sample(channel, at: vm.currentTime)
        let key = track.key(at: vm.currentTime, tolerance: 1e-7)
        let unit = channel == .dolly ? "%.2f 米" : "%.1f°"
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Picker("通道", selection: $channel) {
                    ForEach(Camera3DEdit.Channel.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("camera3D.channel")
                Spacer()
                Text(String(format: unit, value)).monospacedDigit()
                Button {
                    if key != nil { apply(.remove(channel), "删除" + channel.title + "帧") }
                    else { apply(.key(channel, value), "写入" + channel.title + "帧") }
                } label: {
                    Image(systemName: key == nil ? "key" : "key.fill")
                }
                .accessibilityLabel(key == nil ? "写入镜头关键帧" : "删除镜头关键帧")
                .accessibilityIdentifier("camera3D.key")
            }
            if track.isMuted, let property = CameraProperty(rawValue: channel.rawValue) {
                Button("恢复已静音的通道") { vm.setTimelineMute(false, row: .camera(property)) }
            } else {
                Slider(value: Binding(get: { value }, set: {
                    apply(.key(channel, $0), "调整镜头 · " + channel.title, slider: true)
                }), in: channel.range, step: channel == .dolly ? 0.01 : 0.1)
                .accessibilityLabel(channel.title)
                .accessibilityValue(String(format: unit, value))
                .accessibilityIdentifier("camera3D.value")
            }
            HStack {
                Button("还原此帧") { apply(.key(channel, channel.initial), "还原" + channel.title) }
                    .disabled(track.isMuted)
                Spacer()
                if let key {
                    Menu(key.easing.displayName) {
                        ForEach(Easing.allCases.filter { $0 != .bezier }, id: \.self) { easing in
                            Button(easing.displayName) { apply(.easing(channel, easing), "镜头缓动") }
                        }
                    }
                    .accessibilityLabel("镜头缓动")
                }
            }
            if !track.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack {
                        ForEach(track.keys) { item in
                            Button(String(format: "%.2fs · " + unit, item.time, item.value)) {
                                vm.pause(); vm.scrub(to: item.time)
                            }
                            .buttonStyle(.bordered)
                            .tint(key?.id == item.id ? Theme.accent : Theme.blue)
                        }
                    }
                }
            }
        }
    }
}
