import SwiftUI

/// Explicit per-layer proxy authoring, with the same settings and transaction
/// as the reviewed chat command. Accepting never recomputes the preview.
struct RigidStageSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var settings = RigidStage.Settings()
    @State private var proposal: PhysicsProposal?
    @State private var job: Task<Void,Never>?
    @State private var issue = ""
    @State private var initialized = false

    var body: some View {
        NavigationStack {
            Form {
                if let proposal {
                    PhysicsComparison(proposal:proposal) { self.proposal = nil; issue = "" }
                } else {
                    Group {
                        PhysicsWindow(first:$settings.first,last:$settings.last)
                        environment
                        actors
                    }
                    .disabled(job != nil)
                    Section {
                        if let job {
                            ProgressView("正在计算接触和冲量…")
                            Button("停止预演",role:.cancel) { job.cancel() }
                        } else {
                            Button("预演碰撞",action:calculate)
                                .disabled(!settings.valid)
                                .accessibilityIdentifier("rigidStage.preview")
                        }
                    } footer: {
                        Text("只写入可动层的 XY 键；随键障碍保留原有轨道。圆体与旋转矩形的角动力学同时写入旋转键。起始碰撞代理不能重叠，也不得穿过已启用的舞台边界。")
                    }
                }
                if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
            }
            .navigationTitle("刚体碰撞")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } } }
            .onAppear {
                guard !initialized else { return }
                initialized = true
                let range = PhysicsWindow.initial(vm.project,time:vm.currentTime)
                settings.first = range.lowerBound; settings.last = range.upperBound
                if let l = vm.selectedLayer, RigidStage.candidate(l) {
                    settings.bodies = [.init(id:l.id)]
                }
            }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
            .onDisappear { job?.cancel() }
        }
    }

    private var environment: some View {
        Section {
            PhysicsNumber("风力 →",value:$settings.wind)
            PhysicsNumber("重力 ↓",value:$settings.gravity)
            PhysicsNumber("反弹",value:$settings.restitution)
            PhysicsNumber("摩擦",value:$settings.friction)
            Picker("首两物体中心连接",selection:$settings.link) {
                ForEach(RigidStage.Link.allCases,id:\.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }.accessibilityIdentifier("rigidStage.link")
            if settings.link != .free {
                let pair = settings.bodies.prefix(2)
                if pair.count == 2 && pair.contains(where:{ $0.mass > 0 }) {
                    let names = pair.map { vm.project.layer($0.id)?.name ?? "已丢失" }
                    Text(names.joined(separator:" ↔ ") + " · " +
                         (settings.link == .rod ? "保持起始中心距" : "以起始中心距为上限，可松弛") +
                         "。只烘焙运动，不绘制连接线。").font(.caption)
                } else {
                    Text("请先添加两个物体，前两个至少一个可动。").font(.caption).foregroundStyle(.orange)
                }
            }
            if settings.link != .free && settings.bodies.contains(where:\.followsKeys) {
                Text("随键障碍不能和定长杆或限长绳同时使用。").font(.caption).foregroundStyle(.orange)
            }
            Picker("舞台边界",selection:$settings.boundary) {
                ForEach(RigidStage.Boundary.allCases,id:\.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }.accessibilityIdentifier("rigidStage.boundary")
            Toggle("圆体滚动与矩形角动力学 · 写入旋转键",isOn:Binding(get:{ settings.rolling },set:{ enabled in
                settings.rolling = enabled
                if !enabled {
                    for i in settings.bodies.indices { settings.bodies[i].spin = 0 }
                }
            }))
            if settings.rolling { Text("移动圆体和旋转矩形的轴心需在包围盒中心。可设置初始角速度；原方形和定向矩形仍只平移。").font(.caption) }
        } header: {
            Text("舞台与碰撞边界")
        } footer: {
            Text("仅地面保留画布底边，开放舞台移除全部画布墙；物体之间仍发生碰撞。水平与垂直加速度：−4096…4096 px/s²。反弹和摩擦：0…1。")
        }
    }

    private var actors: some View {
        let picked = Set(settings.bodies.map(\.id))
        let choices = vm.project.layers.filter { !picked.contains($0.id) && RigidStage.candidate($0) }
        return Section {
            ForEach($settings.bodies) { $item in
                PhysicsBodyRow(layer:vm.project.layer(item.id),item:$item,rolling:settings.rolling) {
                    let id = item.id
                    if settings.bodies.prefix(2).contains(where:{ $0.id == id }) { settings.link = .free }
                    settings.bodies.removeAll { $0.id == id }
                }
            }
            Menu {
                ForEach(choices) { l in
                    Button(l.name + " · " + String(l.id.uuidString.prefix(4))) {
                        guard settings.bodies.count < 12, !settings.bodies.contains(where: { $0.id == l.id }) else { return }
                        settings.bodies.append(.init(id:l.id))
                    }
                }
            } label: { Label("添加碰撞图层",systemImage:"plus.circle") }
            .disabled(choices.isEmpty || picked.count >= 12)
            .accessibilityIdentifier("rigidStage.add")
        } header: {
            Text("碰撞物体 · \(picked.count)/12")
        } footer: {
            Text("选择无绑定的根级矢量、图片或文字。可用轴对齐矩形、定向矩形、旋转矩形或圆形代理。不按透明轮廓碰撞；开启角动力学时旋转矩形才改变角度。质量 0.1…100，初速 ±4096 px/s。至少一个可动物体。")
        }
    }

    @MainActor private func calculate() {
        guard job == nil, settings.valid else { return }
        issue = ""
        let input = settings, source = vm.project, epoch = vm.documentEpoch, revision = vm.revision
        job = Task { @MainActor in
            defer { job = nil }
            let work = Task.detached(priority:.userInitiated) {
                try PhysicsProposal.rigid(input,in:source,epoch:epoch,revision:revision)
            }
            do {
                let result = try await withTaskCancellationHandler(operation:{ try await work.value },onCancel:{ work.cancel() })
                guard !Task.isCancelled, input == settings else { return }
                proposal = result
            } catch { if !Task.isCancelled { issue = error.localizedDescription } }
        }
    }
}

private struct PhysicsBodyRow: View {
    let layer: Layer?
    @Binding var item: RigidStage.Body
    let rolling: Bool
    let remove: () -> Void

    var body: some View {
        VStack(spacing:10) {
            HStack {
                Text(layer?.name ?? "图层已丢失").font(.headline)
                Text(String(item.id.uuidString.prefix(4))).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("移除",role:.destructive,action:remove).buttonStyle(.borderless)
            }
            Picker("碰撞体",selection:$item.proxy) {
                ForEach(RigidStage.Proxy.allCases,id:\.self) { shape in Text(shape.title).tag(shape) }
            }.pickerStyle(.segmented)
            .onChange(of:item.proxy) { _, proxy in
                if !proxy.allowsSpin { item.spin = 0 }
                if proxy == .rotatingBox { item.followsKeys = false }
            }
            Toggle("固定为障碍",isOn:Binding(get:{ item.mass == 0 },set:{ pinned in
                item.mass = pinned ? 0 : 1
                if pinned { item.velocity = .zero; item.spin = 0 }
                else { item.followsKeys = false }
            }))
            if item.mass == 0 && item.proxy != .rotatingBox {
                Toggle("随整帧线性 XY 键移动",isOn:$item.followsKeys)
                    .accessibilityIdentifier("rigidStage.keyedObstacle")
                if item.followsKeys {
                    Text("每次模拟只能指定一个随键障碍，不会写入它的动画。").font(.caption)
                }
            }
            if item.mass != 0 {
                PhysicsNumber("质量",value:$item.mass)
                PhysicsNumber("初速 →",value:$item.velocity.x)
                PhysicsNumber("初速 ↓",value:$item.velocity.y)
                if rolling && item.proxy.allowsSpin {
                    PhysicsNumber("初始角速度 °/s",value:$item.spin)
                    Text("−3600…3600°/s，正值顺时针。").font(.caption).foregroundStyle(.secondary)
                }
            }
            if !item.valid { Text("请核对质量、速度和角速度。").font(.caption).foregroundStyle(.orange) }
        }
    }
}

struct PhysicsNumber: View {
    let title:String
    @Binding var value:Double
    init(_ title:String,value:Binding<Double>) { self.title = title; _value = value }
    var body: some View {
        LabeledContent(title) {
            TextField(title,value:$value,format:.number.precision(.fractionLength(0...5)))
                .multilineTextAlignment(.trailing).monospacedDigit()
                .keyboardType(.numbersAndPunctuation)
        }
    }
}

private struct PhysicsWindow: View {
    @EnvironmentObject private var vm: AppModel
    @Binding var first:Int
    @Binding var last:Int

    static func initial(_ p:Project,time:Double) -> ClosedRange<Int> {
        let n = p.frameClock.count(seconds:p.duration) ?? 1
        let frame = Int(exactly:(time*p.frameRate).rounded()) ?? 0
        let a = max(0,min(n-2,frame))
        return a...max(a,min(n-1,a+47))
    }

    var body:some View {
        let end = max(0,(vm.project.frameClock.count(seconds:vm.project.duration) ?? 1)-1)
        Section {
            Stepper("开始 · \(first) 帧",value:$first,in:0...max(0,end-1))
                .onChange(of:first) { _,v in last = min(end,min(v+600,max(v+1,last))) }
            Stepper("结束 · \(last) 帧",value:$last,in:min(end,first+1)...min(end,first+600))
            Button("从播放头取 48 帧") {
                let range = Self.initial(vm.project,time:vm.currentTime)
                first = range.lowerBound; last = range.upperBound
            }.disabled(end < 1)
        } header: {
            Text("区间 · \(vm.project.frameClock.display) fps")
        } footer: {
            Text("编号从 0 开始，含首尾两帧。最多 601 帧，结束后保持末帧。")
        }
    }
}

struct PhysicsComparison: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let proposal: PhysicsProposal
    let edit: () -> Void
    @State private var before = false
    @State private var frame:Double
    @State private var painter = ReviewPainter()
    @State private var image:UIImage?
    @State private var failed = false
    @State private var issue = ""
    private struct Sample:Equatable { let frame:Int; let before:Bool }
    private var sample: Sample { Sample(frame:Int(frame.rounded()),before:before) }
    private var stale: Bool { proposal.epoch != vm.documentEpoch || proposal.revision != vm.revision }
    init(proposal:PhysicsProposal,edit:@escaping () -> Void) {
        self.proposal = proposal; self.edit = edit
        _frame = State(initialValue:Double(proposal.preview))
    }
    var body:some View {
        Section {
            Text(proposal.summary).font(.subheadline.monospacedDigit())
            Picker("画面对照",selection:$before) {
                Text("原工程").tag(true)
                Text("预演结果").tag(false)
            }.pickerStyle(.segmented)
            ZStack {
                Checkerboard()
                if let image {
                    Image(uiImage:image).resizable().scaledToFit()
                        .accessibilityLabel(before ? "原工程画面" : "物理预演画面")
                } else if failed {
                    Text("当前帧无法渲染，请检查素材。").padding().background(.regularMaterial)
                } else { ProgressView() }
            }
            .frame(height:226)
            .clipShape(RoundedRectangle(cornerRadius:14))
            .task(id:sample) {
                let key = sample
                image = nil; failed = false
                do { try await Task.sleep(nanoseconds:80_000_000) } catch { return }
                let p = key.before ? proposal.original : proposal.proposed
                let bytes = await painter.image(p,at:p.frameClock.seconds(key.frame))
                guard !Task.isCancelled, sample == key else { return }
                image = bytes.flatMap { UIImage(data:$0) }; failed = image == nil
            }
            HStack {
                Slider(value:$frame,in:Double(proposal.first)...Double(proposal.last),step:1)
                    .accessibilityLabel("预演帧")
                Text("\(sample.frame) 帧").font(.caption.monospacedDigit())
            }
            if stale { Text("工程已更改，请返回重新预演。").foregroundStyle(.orange) }
            if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
            Button("返回调整",action:edit)
            Button("写入可编辑关键帧") {
                do { try vm.applyPhysics(proposal); dismiss() }
                catch { issue = error.localizedDescription }
            }
            .disabled(stale)
            .accessibilityIdentifier("physics.apply")
        } footer: {
            Text("预演不会更改工程。写入后，全部通道可以一次撤销。")
        }
    }
}

private struct SpringGustEntry: Identifiable {
    let id = UUID()
    var gust: SpringFollow.Gust
}

struct SpringFollowSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var source: UUID?
    @State private var follower: UUID?
    @State private var mode = SpringFollow.Mode.all
    @State private var elastic = true
    @State private var first = 0
    @State private var last = 47
    @State private var delay = 2
    @State private var gain = 1.0
    @State private var mass = 1.0
    @State private var stiffness = 144.0
    @State private var damping = 0.7
    @State private var wind = 0.0
    @State private var gravity = 0.0
    @State private var gustEntries = [SpringGustEntry]()
    @State private var initialized = false
    @State private var proposal: PhysicsProposal?
    @State private var job: Task<Void,Never>?
    @State private var issue = ""

    private var settings: SpringFollow.Settings? {
        guard let source, let follower else { return nil }
        let force = mode.translates && elastic
        let selected = SpringFollow.Settings(source:source,follower:follower,mode:mode,first:first,last:last,
            delay:delay,gain:gain,mass:elastic ? mass : 1,stiffness:elastic ? stiffness : 0,
            damping:elastic ? damping : 1,wind:force ? wind : 0,gravity:force ? gravity : 0,
            gusts:force ? gustEntries.map(\.gust) : [])
        return selected.valid && (!elastic || stiffness > 0) ? selected : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if let proposal {
                    PhysicsComparison(proposal:proposal) { self.proposal = nil; issue = "" }
                } else {
                    Group {
                        PhysicsWindow(first:$first,last:$last)
                        routing
                        response
                        if elastic && mode.translates { gustEditor }
                    }.disabled(job != nil)
                    Section {
                        if let job {
                            ProgressView("正在逐帧计算…")
                            Button("停止预演",role:.cancel) { job.cancel() }
                        } else {
                            Button("预演跟随",action:calculate)
                                .disabled(settings == nil)
                                .accessibilityIdentifier("springFollow.preview")
                        }
                    } footer: {
                        Text("读取普通 FK 源骨的原始曲线，以区间起点为基准复制相对变化。只烘焙空白尾段，不链接源骨。")
                    }
                }
                if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
            }
            .navigationTitle("骨骼错帧与弹性")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } } }
            .onAppear {
                guard !initialized else { return }
                initialized = true
                let range = PhysicsWindow.initial(vm.project,time:vm.currentTime)
                first = range.lowerBound; last = range.upperBound
                if let b = vm.selectedBone, SpringFollow.candidate(b) { follower = b.id }
            }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
            .onDisappear { job?.cancel() }
        }
    }

    private var routing: some View {
        let options = vm.project.orderedBones.filter(SpringFollow.candidate)
        return Section {
            Picker("源骨",selection:$source) {
                Text("选择源骨").tag(nil as UUID?)
                ForEach(options.filter { $0.id != follower }) { b in
                    Text(b.name + " · " + String(b.id.uuidString.prefix(4))).tag(Optional(b.id))
                }
            }
            Picker("跟随骨",selection:$follower) {
                Text("选择跟随骨").tag(nil as UUID?)
                ForEach(options.filter { $0.id != source }) { b in
                    Text(b.name + " · " + String(b.id.uuidString.prefix(4))).tag(Optional(b.id))
                }
            }
            Picker("跟随通道",selection:$mode) {
                ForEach(SpringFollow.Mode.allCases,id:\.self) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
            Stepper("错帧 · \(delay)",value:$delay,in:-48...96)
            PhysicsNumber("增益",value:$gain)
        } header: {
            Text("普通 FK 骨骼")
        } footer: {
            Text("负数提前，正数延后，增益 0.01…3。缩放按比例计算，镜像或接近零的缩放不支持。")
        }
    }

    private var gustEditor: some View {
        let start = max(first,gustEntries.last?.gust.stop ?? first)
        let valid = SpringFollow.Gust.valid(gustEntries.map(\.gust),first:first,last:last,mode:mode,
                                           stiffness:stiffness,wind:wind)
        return Section {
            ForEach($gustEntries) { $entry in
                VStack(alignment:.leading) {
                    Stepper("起风 · \(entry.gust.start) 帧",value:$entry.gust.start,in:first...max(first,last-1))
                    Stepper("停风 · \(entry.gust.stop) 帧",value:$entry.gust.stop,in:(first+1)...max(first+1,last))
                    PhysicsNumber("叠加风 →",value:$entry.gust.extra)
                    Button("移除此段",role:.destructive) {
                        let id = entry.id
                        gustEntries.removeAll { $0.id == id }
                    }.buttonStyle(.borderless)
                }
            }
            Button("添加阵风") {
                guard gustEntries.count < 8, start < last else { return }
                let delta = wind > 0 ? -360.0 : 360.0
                let gust = SpringFollow.Gust(start:start,stop:min(start+6,last),extra:delta)
                gustEntries.append(SpringGustEntry(gust:gust))
            }
            .disabled(start >= last || gustEntries.count >= 8 || !valid)
            .accessibilityIdentifier("springFollow.addGust")
            if !valid {
                Text("请按先后设置区间内互不重叠的阵风，停帧须大于起帧。叠加风不能为零，叠加风和合风均不得超限。")
                    .font(.caption).foregroundStyle(.orange)
            }
        } header: {
            Text("定时阵风 · \(gustEntries.count)/8")
        } footer: {
            Text("按项目帧叠加到基础风，沿局部 X 轴，范围 ±4096 px/s²。起风帧起生效，停风帧起恢复基础风；惯性保留。错帧只影响源骨。")
        }
    }

    private var response: some View {
        Section {
            Toggle("叠加弹性惯性",isOn:$elastic)
            if elastic {
                PhysicsNumber("质量",value:$mass)
                PhysicsNumber("刚度",value:$stiffness)
                PhysicsNumber("阻尼比",value:$damping)
                if mode.translates {
                    PhysicsNumber("风力 →",value:$wind)
                    PhysicsNumber("重力 ↓",value:$gravity)
                }
            }
        } header: {
            Text("响应")
        } footer: {
            Text(elastic ? "质量 0.1…100，刚度 1…1600，阻尼比 0…2。风、重力仅作用于平移，单位 px/s²，范围 ±4096。" : "按项目帧率逐帧读取源轨，不加弹簧或外力。")
        }
    }

    @MainActor private func calculate() {
        guard job == nil, let input = settings else { return }
        issue = ""
        let source = vm.project, epoch = vm.documentEpoch, revision = vm.revision
        job = Task { @MainActor in
            defer { job = nil }
            let work = Task.detached(priority:.userInitiated) {
                try PhysicsProposal.spring(input,in:source,epoch:epoch,revision:revision)
            }
            do {
                let result = try await withTaskCancellationHandler(operation:{ try await work.value },onCancel:{ work.cancel() })
                guard !Task.isCancelled, input == settings else { return }
                proposal = result
            } catch { if !Task.isCancelled { issue = error.localizedDescription } }
        }
    }
}
