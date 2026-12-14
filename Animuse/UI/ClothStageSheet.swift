import SwiftUI

/// A mesh tile is a material point. Orange marks the potential release
/// seam, blue marks a pin, and point numbers match the chat contract.
struct ClothStageSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var input = ClothStage.Settings()
    @State private var layerID: UUID?
    @State private var circleID: UUID?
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
                        source
                        range
                        weave
                        release
                        loading
                    }.disabled(job != nil)
                    Section {
                        if let job {
                            ProgressView("正在求解布面约束…")
                            Button("停止预演",role:.cancel) { job.cancel() }
                        } else {
                            Button("预演布面",action:calculate)
                                .disabled(!input.valid || layerID == nil || lastFrame < 1)
                                .accessibilityIdentifier("clothStage.preview")
                        }
                    } footer: {
                        Text("先对照原画稿。确认后将细分原画稿并写入普通节点关键帧，可逐点修改或一次撤销。不会覆盖已有节点轨。")
                    }
                }
                if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
            }
            .navigationTitle("布面与撕裂")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } } }
            .onAppear {
                if !initialized {
                    initialized = true
                    usePlayhead()
                    if let l = vm.selectedLayer, ClothStage.candidate(l) { layerID = l.id }
                }
            }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
            .onDisappear { job?.cancel() }
        }
    }

    private var source: some View {
        Section {
            Picker("布料图层",selection:$layerID) {
                Text("选择矢量层").tag(nil as UUID?)
                ForEach(vm.project.layers.filter(ClothStage.candidate)) { l in
                    Text(l.name+" · "+String(l.id.uuidString.prefix(4))).tag(Optional(l.id))
                }
            }
            .onChange(of:layerID) { _,id in if id == circleID { circleID = nil } }
            .accessibilityIdentifier("clothStage.source")
            Picker("圆形障碍",selection:$circleID) {
                Text("无").tag(nil as UUID?)
                ForEach(vm.project.layers.filter { $0.id != layerID && ClothStage.fixedCandidate($0) }) { l in
                    Text(l.name+" · "+String(l.id.uuidString.prefix(4))).tag(Optional(l.id))
                }
            }
        } header: {
            Text("根级矢量 · 无绑定")
        } footer: {
            Text("首个形状为纯色无描边矩形，可叠加内部凸多边形花纹。钉点跟随原有 XY 位移键。圆障取静止图层包围框长边为直径。")
        }
    }

    private var lastFrame: Int { max(0,(vm.project.frameClock.count(seconds:vm.project.duration) ?? 1)-1) }
    private func usePlayhead() {
        let frame = Int(exactly:(vm.currentTime*vm.project.frameRate).rounded()) ?? 0
        input.first = max(0,min(lastFrame-1,frame))
        input.last = min(lastFrame,input.first+47)
        fixTrigger()
    }
    private func fixTrigger() {
        if input.trigger == .frame {
            input.threshold = max(Double(input.first),min(Double(input.last-1),input.threshold))
        }
    }
    private var range: some View {
        Section {
            Stepper("开始 · \(input.first) 帧",value:$input.first,in:0...max(0,lastFrame-1))
                .onChange(of:input.first) { _,v in
                    input.last = min(lastFrame,min(v+240,max(v+1,input.last)))
                    fixTrigger()
                }
            Stepper("结束 · \(input.last) 帧",value:$input.last,in:min(lastFrame,input.first+1)...min(lastFrame,input.first+240))
                .onChange(of:input.last) { _,_ in fixTrigger() }
            Button("从播放头取 48 帧",action:usePlayhead).disabled(lastFrame < 1)
        } header: {
            Text("区间 · \(vm.project.frameClock.display) fps")
        } footer: {
            Text("编号从 0 开始，含首尾两帧。最多 241 帧且不超过约 20 秒，末帧保持。")
        }
    }

    private func resized() {
        input.pins = [0,input.columns]
        input.seam = min(input.seam,input.columns-1)
        input.depth = min(input.depth,input.rows+1)
    }
    private var weave: some View {
        Section {
            Stepper("横向 · \(input.columns) 格",value:$input.columns,in:2...10)
                .onChange(of:input.columns) { _,_ in resized() }
            Stepper("纵向 · \(input.rows) 格",value:$input.rows,in:2...10)
                .onChange(of:input.rows) { _,_ in resized() }
            Stepper("缝线 · 第 \(input.seam) 列",value:$input.seam,in:1...max(1,input.columns-1))
            ScrollView(.horizontal) {
                Grid(horizontalSpacing:4,verticalSpacing:4) {
                    ForEach(0...input.rows,id:\.self) { r in
                        GridRow {
                            ForEach(0...input.columns,id:\.self) { c in pin(row:r,column:c) }
                        }
                    }
                }.padding(.bottom,8)
            }
            Button("只固定顶角") { input.pins = [0,input.columns] }
        } header: {
            Text("钉点 · \(input.pins.count)/32")
        } footer: {
            Text("点按蓝色钉点可松开。橙色列为撕裂线，改格数会重置为两顶角固定。每格至少 4 px。")
        }
    }
    private func pin(row: Int,column: Int) -> some View {
        let id = row*(input.columns+1)+column
        let fixed = input.pins.contains(id)
        let seam = column == input.seam
        let color: Color = fixed ? .blue : (seam ? .orange : .secondary)
        return Button {
            if fixed { input.pins.removeAll { $0 == id } }
            else if input.pins.count < 32 { input.pins.append(id); input.pins.sort() }
        } label: {
            Text(String(id)).font(.caption.monospacedDigit()).frame(width:40,height:40)
                .foregroundStyle(fixed ? Color.white : color)
                .background(color.opacity(fixed ? 0.95 : 0.14),in:RoundedRectangle(cornerRadius:10))
                .overlay { if seam { RoundedRectangle(cornerRadius:10).stroke(.orange,lineWidth:1.5) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("节点 \(id)" + (seam ? "，缝线" : ""))
        .accessibilityValue(fixed ? "已固定" : "自由")
        .accessibilityIdentifier("clothStage.pin.\(id)")
    }

    private var release: some View {
        Section {
            Picker("触发方式",selection:$input.trigger) {
                ForEach(ClothStage.Trigger.allCases,id:\.self) { kind in Text(kind.title).tag(kind) }
            }
            .pickerStyle(.segmented)
            .onChange(of:input.trigger) { _,kind in
                if kind == .none { input.releaseInterval = 0 }
                input.depth = kind == .none ? 0 : input.rows
                switch kind {
                case .none: input.threshold = 0
                case .frame: input.threshold = Double((input.first+input.last)/2)
                case .strain: input.threshold = 0.001
                }
                fixTrigger()
            }
            if input.trigger == .frame {
                Stepper("解除 · \(Int(input.threshold)) 帧",value:$input.threshold,
                        in:Double(input.first)...Double(max(input.first,input.last-1)),step:1)
            } else if input.trigger == .strain {
                PhysicsNumber("应变比",value:$input.threshold)
            }
            if input.trigger != .none {
                Stepper(input.releaseInterval == 0 ? "同时断开" : "每 \(input.releaseInterval) 帧断开一针",value:$input.releaseInterval,in:0...60)
                Stepper("从下缘解除 \(input.depth) 个缝点",value:$input.depth,in:1...(input.rows+1))
            }
            if !input.valid { Text("检查钉点和数值范围；断开段不能固定。").foregroundStyle(.orange) }
        } header: {
            Text("撕裂")
        } footer: {
            Text("指定帧从该帧向下一帧张开。应变比为缝线两侧跨两格的最大瞬时伸长比例，0.001 表示 0.1%，范围 0.0001…2。达到后整段释放。")
        }
    }

    private var loading: some View {
        Section {
            PhysicsNumber("风力 →",value:$input.wind)
            PhysicsNumber("重力 ↓",value:$input.gravity)
            PhysicsNumber("双向外拉",value:$input.pull)
            PhysicsNumber("刚度",value:$input.stiffness)
            PhysicsNumber("阻尼",value:$input.damping)
            PhysicsNumber("地面 Y",value:$input.floorY)
        } header: {
            Text("受力与接触")
        } footer: {
            Text("风与重力 ±4096 px/s²，外拉 0…4096 px/s²，刚度 0.05…1，阻尼 0…20。地面为舞台 Y 坐标，0 关闭。")
        }
    }

    @MainActor private func calculate() {
        guard job == nil, let target = layerID, input.valid else { return }
        issue = ""
        let settings = input, disk = circleID, project = vm.project, epoch = vm.documentEpoch, revision = vm.revision
        job = Task { @MainActor in
            defer { job = nil }
            let work = Task.detached(priority:.userInitiated) {
                try PhysicsProposal.cloth(settings,layerID:target,circleID:disk,in:project,epoch:epoch,revision:revision)
            }
            do {
                let result = try await withTaskCancellationHandler(operation:{ try await work.value },onCancel:{ work.cancel() })
                guard !Task.isCancelled, input == settings, layerID == target, circleID == disk else { return }
                proposal = result
            } catch { if !Task.isCancelled { issue = error.localizedDescription } }
        }
    }
}
