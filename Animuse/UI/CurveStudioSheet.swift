import SwiftUI

@MainActor
struct CurveStudioSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var vertical
    @State private var draft: CurveSession
    let commit: (CurveSession) throws -> Void
    @State private var active: TimelineChannel?
    @State private var time: Double
    @State private var window: ClosedRange<Double>
    @State private var mode = CurveGestureMode.move
    @State private var add = false
    @State private var compare = true
    @State private var showEvaluated = false
    @State private var motionSummary:String?
    @State private var contactTolerance = "2"
    @State private var contactReference:UUID? = nil
    @State private var secondGripTip:UUID? = nil
    @State private var handoffReceiver:UUID? = nil
    @State private var supportLeft:UUID? = nil
    @State private var supportRight:UUID? = nil
    @State private var supportLFrom = "0"
    @State private var supportLTo = "12"
    @State private var supportRFrom = "10"
    @State private var supportRTo = "24"
    @State private var supportFloor = "0"
    @State private var supportWidth = "10"
    @State private var supportMaxShift = "30"
    @State private var gaitSpeed = "30"
    @State private var gaitMinRun = "3"
    @State private var gaitDrift = "2"
    @State private var transitionCrossing = "10"
    @State private var transitionVelocityDelta = "120"
    @State private var transitionMaxShift = "30"
    @State private var rotationStep = "15"
    @State private var rotationDelta = "360"
    @State private var rotationShift = "45"
    @State private var gripAX = "-20"
    @State private var gripAY = "0"
    @State private var gripBX = "20"
    @State private var gripBY = "0"
    @State private var snap = true
    @State private var showChannels = false
    @State private var askReplace = false
    @State private var askRemove = false
    @State private var name: String
    @State private var problem: String?
    @State private var from = "0"
    @State private var to: String
    @State private var shift = "0"
    @State private var stretch = "1"
    @State private var gain = "1"
    @State private var offset = "0"
    @State private var value = "0"
    @State private var holdFrom = "0"
    @State private var holdTo = "24"
    @State private var holdStep = "2"
    @State private var holdPhase = "0"
    @State private var c1x = "0.42"
    @State private var c1y = "0"
    @State private var c2x = "0.58"
    @State private var c2y = "1"
    @State private var smoothingStrength = "0.5"
    @State private var cycleSource = "0"
    @State private var cycleEnd = "1"
    @State private var noiseAmount = "8"
    @State private var noiseFrequency = "4"
    @State private var noiseSeed = "73"
    @State private var staggerSteps = 4
    @State private var bounceCount = 4
    @State private var bounceHeight = "0.75"
    @State private var elasticAmount = "0.25"
    @State private var elasticReverse = false
    @State private var operation = Operation.scale
    @FocusState private var typing: Bool

    private enum Operation: String, CaseIterable {
        case scale = "时值变换", direct = "精确值", bezier = "贝塞尔"
    }

    init(session: CurveSession, time: Double, commit: @escaping (CurveSession) throws -> Void) {
        _draft = State(initialValue: session)
        _active = State(initialValue: session.state.lanes.first?.row)
        _name = State(initialValue: session.state.name ?? "")
        _time = State(initialValue: time)
        _to = State(initialValue: String(session.state.project.duration))
        _window = State(initialValue: 0...session.state.project.duration)
        self.commit = commit
    }

    private var p: Project { draft.state.project }
    private var selection: Set<TimelineKey> { draft.state.selected }
    private var lanes: [CurveStudio.Lane] { draft.state.lanes }
    private var canSave: Bool { CurveDeck.validName(name) && !lanes.isEmpty }
    private var replacing: Bool { p.curveGroups?.contains { $0.name == name } == true }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if vertical != .compact && !lanes.isEmpty { graph.padding(.horizontal, 14) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if vertical == .compact && !lanes.isEmpty { graph }
                        if !draft.status.isEmpty {
                            Text(draft.status).font(.footnote).foregroundStyle(.secondary)
                                .accessibilityIdentifier("curves.status")
                        }
                        if lanes.isEmpty {
                            Text(draft.available.isEmpty ? "请先在时间线上记录姿势或添加关键帧。" : "从全工程中添加要比较的轨道。")
                                .font(.callout)
                        }
                        trackList
                        if !lanes.isEmpty {
                            intervals
                            editing
                            segmentEditing
                            holdEditing
                        }
                        library
                    }
                    .padding(14)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("多轨曲线")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { draft.undo(); sync() } label: { Image(systemName: "arrow.uturn.backward") }
                        .disabled(!draft.canUndo).accessibilityLabel("撤销草稿")
                        .accessibilityIdentifier("curves.undo")
                    Button { draft.redo(); sync() } label: { Image(systemName: "arrow.uturn.forward") }
                        .disabled(!draft.canRedo).accessibilityLabel("重做草稿")
                        .accessibilityIdentifier("curves.redo")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") { attempt { try commit(draft); dismiss() } }
                        .accessibilityIdentifier("curves.apply")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("收起键盘") { typing = false }
                }
            }
            .sheet(isPresented: $showChannels) {
                CurveChannelPicker(draft: $draft)
                    .onDisappear { repairActive() }
            }
            .alert("未改动工程", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("知道了") { problem = nil }
            } message: { Text(problem ?? "") }
            .confirmationDialog("更新「\(name)」的轨道、顺序、颜色和选帧？", isPresented: $askReplace, titleVisibility: .visible) {
                Button("更新轨道组") { attempt { try draft.save(name) } }
            }
            .confirmationDialog("删除这一组？原动画不受影响。", isPresented: $askRemove, titleVisibility: .visible) {
                Button("删除轨道组", role: .destructive) { attempt { try draft.remove(); name = "" } }
            }
        }
        .interactiveDismissDisabled(draft.state.project != draft.baseline)
        .animuseAppearance()
        .presentationDetents([.large])
    }

    private var graph: some View {
        let plot = CurvePlot(project: p, baseline: compare ? draft.baseline : nil,
                             lanes: lanes, scale: draft.state.scale, window: window,showEvaluated:showEvaluated)
        let focus = plot.series.first(where: { $0.lane.row == active }) ?? plot.series.first
        return VStack(spacing: 7) {
            HStack {
                Picker("纵轴", selection: $draft.state.scale) {
                    ForEach(CurveDeck.Scale.allCases, id: \.self) { scale in Text(scale.title).tag(scale) }
                }.pickerStyle(.segmented).accessibilityIdentifier("curves.scale")
                Button { compare.toggle() } label: {
                    Image(systemName: compare ? "square.on.square.fill" : "square.on.square")
                }.accessibilityLabel("虚线对照编辑前").accessibilityValue(compare ? "开" : "关")
            }
            Toggle("求值曲线（点线）",isOn:$showEvaluated)
                .font(.caption).accessibilityIdentifier("curves.evaluated")
            if showEvaluated {
                Text("实线：原始轨道；短点线：求值采样（最多65个时刻）。骨骼与图层显示实际局部求值（图层尚未叠加父级、沿径、绑定和显隐），相机 XY/变焦及换画显示实际姿态；其他相机通道为动作混合局部轨道。点线只读，不是渲染像素。")
                    .font(.caption2).foregroundStyle(.secondary)
                if plot.series.contains(where:{ $0.evaluationScope == nil }) {
                    Text("部分轨道含不可用姿态，未绘制求值线。").font(.caption2).foregroundStyle(.orange)
                }
            }
            if let focus {
                HStack {
                    Text(CurveStudio.title(focus.lane.row, in: p)).lineLimit(1)
                    Spacer()
                    Text(String(format: "%.4g – %.4g", focus.lower, focus.upper))
                    Text("已选 \(selection.count)").foregroundStyle(Theme.accent).accessibilityIdentifier("curves.count")
                }.font(.caption.monospacedDigit()).foregroundStyle(Color(hexString: focus.lane.ink))
            }
            CurveStudioCanvas(plot: plot, mode: mode, time: time, fps: p.frameRate, snap: snap,
                              active: active, selected: selection) { a, b, size in
                finish(a, b, size: size, plot: plot)
            }
            .frame(height: vertical == .compact ? 208 : 164)
            HStack(spacing: 8) {
                Text(String(format: "%.3fs", window.lowerBound))
                Slider(value: $time, in: window).accessibilityLabel("曲线取样时间")
                Text(String(format: "%.3fs", window.upperBound))
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Picker("拖动模式", selection: $mode) {
                ForEach(CurveGestureMode.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
            }.pickerStyle(.segmented).accessibilityIdentifier("curves.tool")
            HStack {
                Toggle("加选", isOn: $add)
                Toggle("吸附帧", isOn: $snap)
                Spacer()
                Button("清空") { draft.state.selected = [] }.disabled(selection.isEmpty)
                Text(String(format: "%.4fs", time)).monospacedDigit()
            }.font(.caption).toggleStyle(.button)
            if plot.series.contains(where: \.condensed) {
                Text("密集区域已抽样显示。缩放后框选，或用下面的按区间全选。").font(.caption2).foregroundStyle(.orange)
            }
        }
    }

    private func finish(_ a: Vec2, _ b: Vec2, size: Vec2, plot: CurvePlot) {
        typing = false
        let delta = b - a, dragged = Vec2(delta.x * size.x, delta.y * size.y).length >= 4
        let target = max(0, min(1, b.x)) * plot.span + plot.window.lowerBound
        if mode == .box && dragged {
            let keys = plot.inside(a,b)
            let chosen = add ? selection.union(keys) : keys
            guard chosen.count <= CurveDeck.keyLimit else { problem = CurveStudio.Problem.selection.localizedDescription; return }
            draft.state.selected = chosen
            return
        }
        guard let dot = plot.nearest(a, size: size, preferred: active) else { time = target; return }
        active = dot.ref.row
        if dragged {
            let previous = selection
            if !previous.contains(dot.ref) {
                draft.state.selected = add ? previous.union([dot.ref]) : [dot.ref]
            }
            do {
                try draft.drag(mode.filtered(delta), plot: plot, snap: snap)
                if let key = dot.ref.row.track(in: p)?.keys.first(where: { $0.id == dot.ref.keyID }) {
                    useKey(key)
                }
            } catch {
                draft.state.selected = previous
                if (error as? CurveStudio.Problem) != .unchanged { problem = error.localizedDescription }
            }
        } else {
            if add {
                if selection.contains(dot.ref) { draft.state.selected.remove(dot.ref) }
                else if selection.count < CurveDeck.keyLimit { draft.state.selected.insert(dot.ref) }
                else { problem = CurveStudio.Problem.selection.localizedDescription }
            } else { draft.state.selected = [dot.ref] }
            if let key = dot.ref.row.track(in: p)?.keys.first(where: { $0.id == dot.ref.keyID }) { useKey(key) }
        }
    }

    private func useKey(_ key: Keyframe) {
        time = max(window.lowerBound, min(window.upperBound, key.time))
        value = String(key.value)
        if key.easing == .bezier, let a = key.cp1, let b = key.cp2 {
            c1x = String(a.x); c1y = String(a.y); c2x = String(b.x); c2y = String(b.y)
        }
    }

    private var trackList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("轨道 · \(lanes.count)/\(CurveDeck.trackLimit)").font(.headline)
                Spacer()
                Button { showChannels = true } label: { Label("选择轨道", systemImage: "list.bullet") }
                    .accessibilityIdentifier("curves.channels")
            }
            ForEach(lanes) { lane in laneRow(lane) }
            Text("显示原始关键帧，不含修饰器、约束和动作叠加。虚线是打开时的曲线。点圆点选键，拖动可一起调整多轨。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func laneRow(_ lane: CurveStudio.Lane) -> some View {
        let row = lane.row
        var track = row.track(in: p) ?? Track()
        let muted = track.isMuted
        track.modifier = nil; track.muted = nil
        let index = lanes.firstIndex(of: lane) ?? 0
        let count = selection.filter { $0.row == row }.count
        let ink = Color(hexString: lane.ink)
        let readOnly = !CurveStudio.editable(row, in: p)
        return HStack(spacing: 10) {
            Button {
                active = row
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: active == row ? "largecircle.fill.circle" : "circle.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CurveStudio.title(row, in: p)).font(.callout).lineLimit(2)
                        Text("\(count)/\(track.keys.count) 键" + (muted ? " · 静音" : "") + (readOnly ? " · 只读" : ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }.foregroundStyle(ink).accessibilityIdentifier("curves.track." + lane.id)
            Spacer()
            Text(String(format: "%.6g", track.value(at: time))).font(.caption.monospacedDigit())
            Menu {
                Button("仅选本轨窗口内的键") { select([row], range: window, extending: false) }
                Button("加选本轨窗口内的键") { select([row], range: window, extending: true) }
                Button("取消本轨选帧") { draft.state.selected = selection.filter { $0.row != row } }
                Menu("颜色") {
                    ForEach(CurveStudio.palette.indices, id: \.self) { color in
                        Button { draft.state.lanes[index].color = color } label: {
                            Label("\(color + 1)  " + CurveStudio.palette[color], systemImage: lane.color == color ? "checkmark" : "circle.fill")
                                .foregroundStyle(Color(hexString: CurveStudio.palette[color]))
                        }
                    }
                }
                Button("上移") { draft.state.lanes.swapAt(index,index-1) }.disabled(index == 0)
                Button("下移") { draft.state.lanes.swapAt(index,index+1) }.disabled(index+1 >= lanes.count)
                Button("移出视图", role: .destructive) { attempt { try draft.toggle(row); repairActive() } }
            } label: { Image(systemName: "ellipsis.circle").frame(width: 36, height: 42) }
            .accessibilityLabel("调整轨道 " + CurveStudio.title(row, in: p))
        }
    }

    private var intervals: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("按区间选帧 · 秒").font(.headline)
            HStack {
                field("从", $from, "from")
                field("到", $to, "to")
                Button("全片") { from = "0"; to = String(p.duration); window = 0...p.duration }
            }
            HStack {
                Button("选中此段") {
                    attempt {
                        let range = try readRange()
                        select(lanes.map(\.row).filter { CurveStudio.editable($0, in: p) }, range: range, extending: add)
                    }
                }.accessibilityIdentifier("curves.range")
                Button("仅此刻") { from = String(time); to = String(time) }
                Button("放大此段") {
                    attempt {
                        let range = try readRange()
                        guard range.upperBound - range.lowerBound > 1e-8 else { throw CurveStudio.Problem.range }
                        window = range
                        time = max(range.lowerBound,min(range.upperBound,time))
                    }
                }
            }.buttonStyle(.bordered).font(.subheadline)
            if let active,let target = CurveStudio.MotionTarget(row:active) {
                DisclosureGroup("动作衔接检查（当前帧）") {
                    field("跨帧最大位移 px",$transitionCrossing,"transitionCrossing")
                    field("最大速度变化 px/s",$transitionVelocityDelta,"transitionVelocityDelta")
                    Text("当前帧 F 为新动作首帧，读取 F−2 至 F+1。检查跨帧距离及前后速度向量变化，不把正常转向自动认定为错误。")
                        .font(.caption2).foregroundStyle(.secondary)
                    Button("检查衔接") {
                        attempt {
                            guard let frame = Int(exactly:(time*p.frameRate).rounded()),
                                  abs(p.frameClock.seconds(frame)-time) <= 1e-8
                            else { throw CurveStudio.Problem.range }
                            let endpoint:CurveStudio.MotionTarget
                            if case .bone(let id,_) = active,p.bone(id)?.parentID == nil { endpoint = .boneHead(id) }
                            else { endpoint = target }
                            let report = try CurveStudio.inspectTransition(endpoint,frame:frame,
                                maxCrossing:try number(transitionCrossing),maxVelocityDelta:try number(transitionVelocityDelta),in:p)
                            func fmt(_ value:Double?) -> String { value.map { String(format:"%.3f",$0) } ?? "不可用" }
                            let status = report.status == "within_tolerance" ? "容差内" : report.status == "incomplete" ? "样本不完整" : "超出容差"
                            let missingFrames = report.missing.map { String($0) }.joined(separator:",")
                            let lines: [String] = [
                                "衔接 F\(frame) · \(status)",
                                "跨帧位移 \(fmt(report.crossing)) px",
                                "入段速度变化 \(fmt(report.incomingDelta)) px/s",
                                "出段速度变化 \(fmt(report.outgoingDelta)) px/s",
                                "缺失帧：\(missingFrames)",
                                "仅为所选根骨骨头、其他骨尾或图层轴心的离散几何检查，不验证最终像素。"
                            ]
                            motionSummary = lines.joined(separator:"\n")
                        }
                    }.buttonStyle(.bordered).accessibilityIdentifier("curves.transitionCheck")
                    DisclosureGroup("多骨旋转衔接（2–16 条旋转轨）") {
                        let ids = lanes.compactMap { lane -> UUID? in
                            if case .bone(let id,.rotation) = lane.row { return id }
                            return nil
                        }
                        Text("仅使用当前曲线组中的骨骼旋转轨，共 \(ids.count) 条。按未环绕的局部角度修正；不保证足底接触或全身像素连续性。")
                            .font(.caption2).foregroundStyle(.secondary)
                        field("每帧最大角度差 °",$rotationStep,"rotationStep")
                        field("最大角速度变化 °/s",$rotationDelta,"rotationDelta")
                        field("最大修正角度 °",$rotationShift,"rotationShift")
                        Button("检查旋转接缝") {
                            attempt {
                                guard let cut = Int(exactly:(time*p.frameRate).rounded()),
                                      abs(p.frameClock.seconds(cut)-time) <= 1e-8 else { throw CurveStudio.Problem.range }
                                let r = try CurveStudio.inspectRotationTransition(ids,frame:cut,maxStep:try number(rotationStep),
                                    maxDelta:try number(rotationDelta),in:p)
                                let measurement = String(format:"最大角步 %.3f° · 最大角速度变化 %.3f°/s",r.maxStep,r.maxDelta)
                                motionSummary = [r.status,measurement,"缺失样本时不得认定通过。"].joined(separator:"\n")
                            }
                        }.buttonStyle(.bordered).disabled(!(2...16).contains(ids.count))
                        Button("预演多骨旋转修正") {
                            attempt {
                                let range = try readRange()
                                guard let first = Int(exactly:ceil(range.lowerBound*p.frameRate-1e-9)),
                                      let last = Int(exactly:floor(range.upperBound*p.frameRate+1e-9)),
                                      let cut = Int(exactly:(time*p.frameRate).rounded()),
                                      abs(p.frameClock.seconds(cut)-time) <= 1e-8 else { throw CurveStudio.Problem.range }
                                try draft.repairRotationTransition(ids,first:first,last:last,cut:cut,maxStep:try number(rotationStep),
                                    maxDelta:try number(rotationDelta),maxShift:try number(rotationShift))
                            }
                        }.buttonStyle(.bordered).disabled(!(2...16).contains(ids.count))
                            .accessibilityIdentifier("curves.rotationTransitionRepair")
                    }
                    if case .bone(let root,_) = active,p.bone(root)?.parentID == nil {
                        field("最大修正位移 px",$transitionMaxShift,"transitionMaxShift")
                        Text("修正使用选定范围的首末姿态、前后相邻帧速度，当前帧为接缝。只改无约束 FK 根骨 XY；子骨随动，脚部接触需另行检查。")
                            .font(.caption2).foregroundStyle(.secondary)
                        Button("预演根骨衔接修正") {
                            attempt {
                                let range = try readRange()
                                guard let first = Int(exactly:ceil(range.lowerBound*p.frameRate-1e-9)),
                                      let last = Int(exactly:floor(range.upperBound*p.frameRate+1e-9)),
                                      let cut = Int(exactly:(time*p.frameRate).rounded()),
                                      abs(p.frameClock.seconds(cut)-time) <= 1e-8 else { throw CurveStudio.Problem.range }
                                try draft.repairTransition(root:root,first:first,last:last,cut:cut,maxCrossing:try number(transitionCrossing),
                                    maxVelocityDelta:try number(transitionVelocityDelta),maxShift:try number(transitionMaxShift))
                            }
                        }.buttonStyle(.bordered).accessibilityIdentifier("curves.transitionRepair")
                        DisclosureGroup("双脚锁地联合修正") {
                            Text("整段必须为双脚已锁地的支撑阶段。选择两条独立 IK 链末端，原手柄不改动。")
                                .font(.caption2).foregroundStyle(.secondary)
                            Picker("第一脚",selection:$supportLeft) {
                                Text("请选择").tag(nil as UUID?)
                                ForEach(p.bones.filter { $0.ikChain != nil && $0.id != root }) { b in Text(b.name).tag(Optional(b.id)) }
                            }
                            Picker("第二脚",selection:$supportRight) {
                                Text("请选择").tag(nil as UUID?)
                                ForEach(p.bones.filter { $0.ikChain != nil && $0.id != root }) { b in Text(b.name).tag(Optional(b.id)) }
                            }
                            field("接触容差 px",$contactTolerance,"transitionContactTolerance")
                            Button("预演双脚锁地衔接") {
                                attempt {
                                    let range = try readRange()
                                    guard let left = supportLeft,let right = supportRight,
                                          let first = Int(exactly:ceil(range.lowerBound*p.frameRate-1e-9)),
                                          let last = Int(exactly:floor(range.upperBound*p.frameRate+1e-9)),
                                          let cut = Int(exactly:(time*p.frameRate).rounded()),
                                          abs(p.frameClock.seconds(cut)-time) <= 1e-8 else { throw CurveStudio.Problem.range }
                                    try draft.repairTransition(root:root,first:first,last:last,cut:cut,maxCrossing:try number(transitionCrossing),
                                        maxVelocityDelta:try number(transitionVelocityDelta),maxShift:try number(transitionMaxShift),
                                        feet:[left,right],contactTolerance:try number(contactTolerance))
                                }
                            }.buttonStyle(.bordered).disabled(supportLeft == nil || supportRight == nil || supportLeft == supportRight)
                                .accessibilityIdentifier("curves.plantedTransitionRepair")
                        }
                    }
                }
                Button("检查世界空间轨迹") {
                    attempt {
                        let range = try readRange()
                        guard let first = Int(exactly:ceil(range.lowerBound*p.frameRate)),
                              let last = Int(exactly:floor(range.upperBound*p.frameRate)),
                              first >= 0,last > first,last <= Int(Int32.max) else { throw CurveStudio.Problem.range }
                        let step = max(1,(last-first+10)/11)
                        let report = try CurveStudio.motion(target,first:first,last:last,step:step,in:p)
                        let points = report.samples.map { sample in
                            if let pt = sample.position { return String(format:"F%d: %.2f, %.2f",sample.frame,pt.x,pt.y) }
                            return "F\(sample.frame): 不可用"
                        }
                        let peak = report.peakSpeed.map { String(format:"%.2f px/s",$0) } ?? "不可用"
                        let accel = report.peakAcceleration.map { String(format:"%.2f px/s²",$0) } ?? "不可用"
                        motionSummary = CurveStudio.title(active,in:p)+"\n"+(report.scope == "stage_bone_endpoint" ? "骨尾" : "图层仿射轴心（非蒙皮点）")+" · 投影前\n"+points.joined(separator:"\n")+"\n采样峰值速度 "+peak+" · 加速度 "+accel+"\n仅为离散运动测量，不判断画面质量。"
                    }
                }.buttonStyle(.bordered).accessibilityIdentifier("curves.worldMotion")
                .alert("世界空间轨迹",isPresented:Binding(get:{ motionSummary != nil },set:{ if !$0 { motionSummary = nil } })) {
                    Button("关闭",role:.cancel) { motionSummary = nil }
                } message: { Text(motionSummary ?? "") }
            }
            if let active,case .bone(let id,_) = active {
                HStack {
                    field("锁地容差（像素）",$contactTolerance,"contactTolerance")
                    Button("检查骨尾锁地") {
                        attempt {
                            let range = try readRange()
                            guard let first = Int(exactly:ceil(range.lowerBound*p.frameRate-1e-9)),
                                  let last = Int(exactly:floor(range.upperBound*p.frameRate+1e-9))
                            else { throw CurveStudio.Problem.range }
                            let report = try CurveStudio.contact(.boneTail(id),first:first,last:last,
                                                                 tolerance:try number(contactTolerance),in:p)
                            let status = report.status == "within_tolerance" ? "容差内" : report.status == "incomplete" ? "样本不完整" : "超出容差"
                            let firstBad = report.firstViolation.map { String($0) } ?? "无"
                            let firstMissing = report.firstMissing.map { String($0) } ?? "无"
                            let measurement = String(format:"最大漂移 %.3f px · F%d",report.maxDrift,report.maxDriftFrame)
                            let lines: [String] = [
                                "\(status) · 骨尾相对首帧",measurement,
                                "超差 \(report.violationCount) 帧 · 首次 F\(firstBad)",
                                "缺失 \(report.missingCount) 帧 · 首次 F\(firstMissing)",
                                "仅检查用户声明的锁地区间，不自动判断地面或画面接触。"
                            ]
                            motionSummary = lines.joined(separator:"\n")
                        }
                    }.buttonStyle(.bordered).accessibilityIdentifier("curves.contactCheck")
                }
                Button("预演 IK 锁地修正") {
                    attempt {
                        let range = try readRange()
                        guard let first = Int(exactly:ceil(range.lowerBound*p.frameRate-1e-9)),
                              let last = Int(exactly:floor(range.upperBound*p.frameRate+1e-9))
                        else { throw CurveStudio.Problem.range }
                        try draft.repairPlant(tip:id,first:first,last:last,tolerance:try number(contactTolerance))
                    }
                }.buttonStyle(.bordered).accessibilityIdentifier("curves.contactRepair")
                .disabled(p.bone(id)?.ikChain == nil)
                Text("仅支持独占单手柄、全权重、线性轨的现有 IK 链。相邻帧保护，复检不合格则整批拒绝；应用后才写入工程。")
                    .font(.caption2).foregroundStyle(.secondary)
                Picker("移动接触参照（图层轴心）",selection:$contactReference) {
                    Text("请选择图层").tag(nil as UUID?)
                    ForEach(p.layers.filter { $0.kind == .vector || $0.kind == .image }) { layer in
                        Text(layer.name).tag(Optional(layer.id))
                    }
                }.accessibilityIdentifier("curves.contactReference")
                Button("检查骨尾与道具轴心接触") {
                    attempt {
                        let range = try readRange()
                        guard let reference = contactReference,
                              let first = Int(exactly:ceil(range.lowerBound*p.frameRate-1e-9)),
                              let last = Int(exactly:floor(range.upperBound*p.frameRate+1e-9))
                        else { throw CurveStudio.Problem.range }
                        let result = try CurveStudio.relativeContact(.boneTail(id),reference:.layerPivot(reference),
                            first:first,last:last,tolerance:try number(contactTolerance),in:p)
                        let r = result.contact
                        let status = r.status == "within_tolerance" ? "容差内" : r.status == "incomplete" ? "样本不完整" : "超出容差"
                        let measurement = String(format:"首帧距离 %.3f px\n最大距离 %.3f px · F%d",result.firstSeparation,r.maxDrift,r.maxDriftFrame)
                        let lines: [String] = [
                            status,measurement,
                            "超差 \(r.violationCount) 帧 · 缺失 \(r.missingCount) 帧",
                            "仿射轴心仅为几何参照，不代表实际握持像素。"
                        ]
                        motionSummary = lines.joined(separator:"\n")
                    }
                }.buttonStyle(.bordered).disabled(contactReference == nil).accessibilityIdentifier("curves.movingContact")
                Button("预演 IK 跟随道具修正") {
                    attempt {
                        let range = try readRange()
                        guard let reference = contactReference,
                              let first = Int(exactly:ceil(range.lowerBound*p.frameRate-1e-9)),
                              let last = Int(exactly:floor(range.upperBound*p.frameRate+1e-9))
                        else { throw CurveStudio.Problem.range }
                        try draft.repairPlant(tip:id,reference:reference,first:first,last:last,tolerance:try number(contactTolerance))
                    }
                }.buttonStyle(.bordered).disabled(contactReference == nil || p.bone(id)?.ikChain == nil)
                    .accessibilityIdentifier("curves.movingContactRepair")
                supportPanel(center:id)
                DisclosureGroup("道具骨交接（当前帧）") {
                    let giver = p.bone(id)?.activeParentID(at:time)
                    Text("当前所选骨骼必须是道具控制骨；骨头为握点，原父骨与接收骨的骨尾均需在容差内。")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text("原父骨："+(giver.flatMap { p.bone($0)?.name } ?? "无"))
                    Picker("接收骨",selection:$handoffReceiver) {
                        Text("请选择").tag(nil as UUID?)
                        ForEach(p.bones.filter { $0.id != id && $0.id != giver && !$0.isIKTarget }) { bone in
                            Text(bone.name).tag(Optional(bone.id))
                        }
                    }
                    Button("预演交接并保持世界位置") {
                        attempt {
                            guard let giver,let receiver = handoffReceiver,
                                  let frame = Int(exactly:(time*p.frameRate).rounded()),
                                  abs(p.frameClock.seconds(frame)-time) <= 1e-8
                            else { throw CurveStudio.Problem.range }
                            try draft.handoff(prop:id,giver:giver,receiver:receiver,frame:frame,tolerance:try number(contactTolerance))
                        }
                    }.buttonStyle(.bordered).disabled(giver == nil || handoffReceiver == nil)
                        .accessibilityIdentifier("curves.propHandoff")
                }
                DisclosureGroup("双手协同握持") {
                    Picker("第二条 IK 链末端",selection:$secondGripTip) {
                        Text("请选择").tag(nil as UUID?)
                        ForEach(p.bones.filter { $0.id != id && $0.ikChain != nil }) { bone in
                            Text(bone.name).tag(Optional(bone.id))
                        }
                    }
                    HStack { field("第一手 X",$gripAX,"gripAX"); field("Y",$gripAY,"gripAY") }
                    HStack { field("第二手 X",$gripBX,"gripBX"); field("Y",$gripBY,"gripBY") }
                    Text("两点坐标相对道具原始轴心；随道具旋转、缩放。两条链独立，失败整批撤回。")
                        .font(.caption2).foregroundStyle(.secondary)
                    Button("预演双手修正") {
                        attempt {
                            let range = try readRange()
                            guard let ref = contactReference,let second = secondGripTip,
                                  let first = Int(exactly:ceil(range.lowerBound*p.frameRate-1e-9)),
                                  let last = Int(exactly:floor(range.upperBound*p.frameRate+1e-9))
                            else { throw CurveStudio.Problem.range }
                            try draft.repairDualGrip(id,second,reference:ref,
                                firstOffset:Vec2(try number(gripAX),try number(gripAY)),
                                secondOffset:Vec2(try number(gripBX),try number(gripBY)),
                                first:first,last:last,tolerance:try number(contactTolerance))
                        }
                    }.buttonStyle(.bordered).disabled(contactReference == nil || secondGripTip == nil || p.bone(id)?.ikChain == nil)
                        .accessibilityIdentifier("curves.dualGripRepair")
                }
                Text("移动修正仅支持独立根图层轴心，原道具不改动。骨骼绑定、沿径、网格等参照拒绝修正。")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("先选择已知脚掌应静止的区间，逐帧检查（最多121帧）。容差由你指定。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Text("含首尾；按区间全选只选可编辑通道。选帧会保留在放大窗口外。")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(12).animuseGlass(cornerRadius: 16)
    }

    private func supportPanel(center:UUID) -> some View {
        DisclosureGroup("支撑与重心参照检查") {
            Text("当前骨头为重心参照（非真实质心）；左右脚骨尾为支撑点。填写含首尾的明确支撑区间，允许重叠但不可留空。")
                .font(.caption2).foregroundStyle(.secondary)
            Picker("第一支撑脚",selection:$supportLeft) {
                Text("请选择").tag(nil as UUID?)
                ForEach(p.bones.filter { $0.id != center && !$0.isIKTarget }) { bone in
                    Text(bone.name).tag(Optional(bone.id))
                }
            }
            Picker("第二支撑脚",selection:$supportRight) {
                Text("请选择").tag(nil as UUID?)
                ForEach(p.bones.filter { $0.id != center && !$0.isIKTarget }) { bone in
                    Text(bone.name).tag(Optional(bone.id))
                }
            }
            HStack { field("第一脚起帧",$supportLFrom,"supportLFrom"); field("末帧",$supportLTo,"supportLTo") }
            HStack { field("第二脚起帧",$supportRFrom,"supportRFrom"); field("末帧",$supportRTo,"supportRTo") }
            HStack { field("地面Y",$supportFloor,"supportFloor"); field("脚半宽",$supportWidth,"supportWidth") }
            DisclosureGroup("自动识别候选步态区间（当前选帧范围）") {
                field("近地最大速度 px/s",$gaitSpeed,"gaitSpeed")
                field("最短支撑帧数",$gaitMinRun,"gaitMinRun")
                field("累计漂移容差 px",$gaitDrift,"gaitDrift")
                Text("使用上方地面 Y 与锁地容差，按项目帧率逐帧读取骨尾。缺失、近地高速、穿地及证据不足不视为支撑；候选不自动应用。")
                    .font(.caption2).foregroundStyle(.secondary)
                Button("识别步态候选") {
                    attempt {
                        let range = try readRange()
                        guard let left = supportLeft,let right = supportRight,
                              let first = Int(exactly:ceil(range.lowerBound*p.frameRate-1e-9)),
                              let last = Int(exactly:floor(range.upperBound*p.frameRate+1e-9)),
                              let minRun = Int(gaitMinRun) else { throw CurveStudio.Problem.range }
                        let report = try CurveStudio.gaitAnalysis(left:left,right:right,first:first,last:last,
                            floorY:try number(supportFloor),floorTolerance:try number(contactTolerance),
                            maxSpeed:try number(gaitSpeed),minRun:minRun,driftTolerance:try number(gaitDrift),in:p)
                        func ranges(_ foot:CurveStudio.FootGait) -> String {
                            let list = foot.candidates.prefix(8).map { "F\($0.lowerBound)–\($0.upperBound)" }
                            return (list.isEmpty ? "无" : list.joined(separator:"，")) + (foot.candidates.count > 8 ? "（另有 \(foot.candidates.count-8) 段）" : "")
                        }
                        let lines: [String] = [
                            "第一脚候选：\(ranges(report.left))",
                            "第二脚候选：\(ranges(report.right))",
                            "左/右/双支撑 \(report.leftOnly)/\(report.rightOnly)/\(report.doubleSupport) 帧",
                            "腾空候选 \(report.flight) · 不确定 \(report.uncertain) · 缺失 \(report.missing) 帧",
                            "累计漂移超差 左 \(report.left.driftFrames) / 右 \(report.right.driftFrames) 帧",
                            "近地快速位移 左 \(report.left.fastEdges) / 右 \(report.right.fastEdges) 个帧间隔",
                            "仅为几何候选；修正需另行确认。"
                        ]
                        motionSummary = lines.joined(separator:"\n")
                    }
                }.buttonStyle(.bordered).disabled(supportLeft == nil || supportRight == nil)
                    .accessibilityIdentifier("curves.gaitCandidates")
            }
            Button("逐帧检查支撑稳定性") {
                attempt {
                    guard let left = supportLeft,let right = supportRight,
                          let lf = Int(supportLFrom),let lt = Int(supportLTo),
                          let rf = Int(supportRFrom),let rt = Int(supportRTo),
                          lf <= lt,rf <= rt else { throw CurveStudio.Problem.range }
                    let report = try CurveStudio.supportBalance(center:center,left:left,right:right,
                        schedule:.init(left:lf...lt,right:rf...rt),floorY:try number(supportFloor),
                        tolerance:try number(contactTolerance),halfWidth:try number(supportWidth),in:p)
                    let status = report.status == "within_tolerance" ? "容差内" : report.status == "incomplete" ? "样本不完整" : "超出容差"
                    let measurement = String(format:"最大越界 %.3f · 漂移 %.3f · 离地 %.3f px",report.worstOutside,report.worstDrift,report.worstFloorError)
                    let lines: [String] = [
                        "\(status) · 单脚/双脚支撑 \(report.leftOnly)/\(report.rightOnly)/\(report.doubleSupport) 帧",
                        "重心参照越界 \(report.outside) 帧 · 脚滑 \(report.sliding) 帧 · 离地 \(report.offFloor) 帧",
                        measurement,
                        "缺失 \(report.missing) 帧。仅为二维几何检查，不是动力学平衡判定。"
                    ]
                    motionSummary = lines.joined(separator:"\n")
                }
            }.buttonStyle(.bordered).disabled(supportLeft == nil || supportRight == nil)
                .accessibilityIdentifier("curves.supportBalance")
            field("最大水平修正（像素）",$supportMaxShift,"supportMaxShift")
            Button("预演重心参照修正") {
                attempt {
                    guard let left = supportLeft,let right = supportRight,
                          let lf = Int(supportLFrom),let lt = Int(supportLTo),
                          let rf = Int(supportRFrom),let rt = Int(supportRTo),lf <= lt,rf <= rt
                    else { throw CurveStudio.Problem.range }
                    try draft.repairSupport(center:center,left:left,right:right,schedule:.init(left:lf...lt,right:rf...rt),
                        floorY:try number(supportFloor),tolerance:try number(contactTolerance),
                        halfWidth:try number(supportWidth),maxShift:try number(supportMaxShift))
                }
            }.buttonStyle(.bordered).disabled(supportLeft == nil || supportRight == nil)
                .accessibilityIdentifier("curves.supportRepair")
            Text("仅修正独立根骨水平线性轨；脚部位置、重心高度及相邻帧必须通过复检，超限整批拒绝。")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var holdEditing: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("逐帧节奏 · 自定留格").font(.headline)
            Text("步长填正整数，相位从 0 到步长减 1。图层、独立 FK 和相机轨须在入帧和出帧已有键；出帧不变。同轨有动作覆盖时请先暂停对应引用。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                field("入帧", $holdFrom, "holdFrom")
                field("出帧", $holdTo, "holdTo")
                field("步长", $holdStep, "holdStep")
                field("相位", $holdPhase, "holdPhase")
            }
            Button("预演留格") {
                attempt {
                    guard let first = Int(holdFrom), let last = Int(holdTo),
                          let step = Int(holdStep), let phase = Int(holdPhase) else { throw CurveStudio.Problem.range }
                    try draft.stepFrames(from:first,to:last,step:step,phase:phase)
                }
            }.buttonStyle(.borderedProminent).accessibilityIdentifier("curves.holdPreview")
        }.padding(12).animuseGlass(cornerRadius:16)
    }

    private func select(_ rows: [TimelineChannel], range: ClosedRange<Double>, extending: Bool) {
        attempt {
            let found = try CurveStudio.selection(rows, from: range.lowerBound, to: range.upperBound, in: p)
            let chosen = extending ? selection.union(found) : found
            guard chosen.count <= CurveDeck.keyLimit else { throw CurveStudio.Problem.selection }
            draft.state.selected = chosen
        }
    }

    private var editing: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("编辑 \(selection.count) 个选帧").font(.headline)
            Picker("编辑类型", selection: $operation) {
                ForEach(Operation.allCases, id: \.self) { op in Text(op.rawValue).tag(op) }
            }.pickerStyle(.segmented)
            switch operation {
            case .scale:
                HStack { field("位移（秒）", $shift, "shift"); field("时间倍率", $stretch, "stretch") }
                HStack { field("值倍率", $gain, "gain"); field("值偏移", $offset, "offset") }
                Text("以区间起点为时间锚点，先缩放后偏移。每个选帧都使用相同的数值参数。")
                    .font(.caption).foregroundStyle(.secondary)
            case .direct:
                field("把所有选帧改为", $value, "value")
            case .bezier:
                tangents
            }
            HStack {
                Button("预览修改") { preview() }
                    .buttonStyle(.borderedProminent).disabled(selection.isEmpty)
                    .accessibilityIdentifier("curves.preview")
                Spacer()
                Button("吸附整帧") { attempt { try draft.edit(.snapFrames) } }
                    .disabled(selection.isEmpty)
                    .accessibilityIdentifier("curves.snapFrames")
                Menu("套用缓动") {
                    ForEach(Easing.allCases, id: \.self) { ease in
                        Button(ease.displayName) { attempt { try draft.edit(.easing(ease)) } }
                    }
                }.disabled(selection.isEmpty)
            }
            Text("先预览修改，再点右上角「应用」写入。仅填写参数不会改变动画。").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var staggerEditing: some View {
        VStack(alignment:.leading,spacing:8) {
            Stepper("阶梯错动 · \(staggerSteps) 级",value:$staggerSteps,in:SegmentMotion.staggerSteps)
                .accessibilityIdentifier("curves.staggerSteps")
            HStack {
                Button("预览阶梯错动") { attempt { try draft.edit(.stagger(steps:staggerSteps)) } }
                    .accessibilityIdentifier("curves.stagger")
                Button("取消错动，恢复原曲线") { attempt { try draft.edit(.stagger(steps:1)) } }
                    .accessibilityIdentifier("curves.clearStagger")
            }.disabled(selection.isEmpty)
            Text("按时间等分每个出发键到下一键的原曲线，保持每级起点值。不加键，不移动其他轨道。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var reboundEditing: some View {
        DisclosureGroup("自定义弹跳与弹性") {
            VStack(alignment:.leading,spacing:8) {
                Stepper("弹跳 · \(bounceCount) 次",value:$bounceCount,in:SegmentMotion.bounceCounts)
                    .accessibilityIdentifier("curves.bounceCount")
                field("每次相对上次的高度（0.1–1）",$bounceHeight,"bounceHeight")
                Button("预览自定义弹跳") {
                    attempt { try draft.edit(.rebound(.bounce(count:bounceCount,height:number(bounceHeight)))) }
                }.disabled(selection.isEmpty).accessibilityIdentifier("curves.customBounce")
                Divider()
                field("首次越界幅度（键值差的 0.01–1 倍）",$elasticAmount,"elasticAmount")
                Toggle("反向：在起点前蓄力",isOn:$elasticReverse)
                    .accessibilityIdentifier("curves.elasticReverse")
                Button("预览自定义弹性") {
                    attempt { try draft.edit(.rebound(.elastic(amplitude:number(elasticAmount),reverse:elasticReverse))) }
                }.disabled(selection.isEmpty).accessibilityIdentifier("curves.customElastic")
                Button("取消自定义回弹，恢复原曲线") {
                    attempt { try draft.edit(.rebound(nil)) }
                }.disabled(selection.isEmpty).accessibilityIdentifier("curves.clearRebound")
                Text("两种效果互相替换，保留原缓动和手柄。弹跳不越过终点；弹性正向越过终点，反向先向相反方向移动。短曲段可能看不清每次回弹。")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(.top,6)
        }
    }

    private var segmentEditing: some View {
        DisclosureGroup("逐键运动 · 回弹、阶梯错动、平滑、回指与噪声") {
            VStack(alignment:.leading,spacing:10) {
                Text("作用于选中的出发键。套用新缓动会替换原曲线和逐键运动。")
                    .font(.caption).foregroundStyle(.secondary)
                if selection.count == 1, let ref = selection.first,
                   let key = ref.row.track(in:p)?.keys.first(where:{ $0.id == ref.keyID }),
                   let motion = key.motion {
                    Text("当前：" + motion.label(at:key.time)).font(.callout.monospacedDigit())
                    Button("读入参数") {
                        switch motion.mode {
                        case .rangeCycle: cycleSource = String(key.time-motion.a); cycleEnd = String(key.time-motion.b)
                        case .customNoise: noiseAmount = String(motion.a); noiseFrequency = String(motion.b); noiseSeed = String(motion.seed)
                        case .customBounce:
                            if let count = Int(exactly:motion.a) { bounceCount = count }
                            bounceHeight = String(motion.b)
                        case .customElastic:
                            elasticAmount = String(motion.a); elasticReverse = motion.b == 1
                        case .neighborSmooth: break
                        case .stagger: if let steps = motion.staggerCount { staggerSteps = steps }
                        }
                    }.disabled(motion.mode == .neighborSmooth)
                }
                reboundEditing
                Divider()
                staggerEditing
                Divider()
                Button("预览邻键平滑") { attempt { try draft.edit(.neighborSmooth) } }
                    .disabled(selection.isEmpty).accessibilityIdentifier("curves.neighborSmooth")
                Divider()
                field("数值平滑强度（0–1，不含 0）",$smoothingStrength,"smoothingStrength")
                Button("预览关键帧数值平滑") {
                    attempt { try draft.smoothValues(strength:number(smoothingStrength)) }
                }.disabled(selection.isEmpty).accessibilityIdentifier("curves.smoothValues")
                Button("预览清理冗余静止键") { attempt { try draft.removeRedundantKeys() } }
                    .disabled(selection.isEmpty).accessibilityIdentifier("curves.removeRedundantKeys")
                Text("仅删除相邻线性段数值完全相同的无标签内部选键，保留首尾及切镜；不改连续标量曲线。")
                    .font(.caption).foregroundStyle(.secondary)
                Text("按相邻键时间间隔调整选中内部键的数值；保留时间、首尾键及未选键。不会修改程序化轨道。")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                HStack { field("旧段起点（秒）",$cycleSource,"cycleFrom"); field("旧段终点（秒）",$cycleEnd,"cycleTo") }
                Button("预览回指循环") {
                    attempt { try draft.edit(.rangeCycle(from:number(cycleSource),to:number(cycleEnd))) }
                }.disabled(selection.isEmpty).accessibilityIdentifier("curves.rangeCycle")
                Text("从选中键开始重复较早区间，含起点、不含终点，直到下一键或片尾。")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                HStack { field("幅度",$noiseAmount,"noiseAmount"); field("频率 Hz",$noiseFrequency,"noiseFrequency"); field("种子",$noiseSeed,"noiseSeed") }
                Button("预览自定义噪声") {
                    attempt {
                        guard let seed = Int(exactly:try number(noiseSeed)) else { throw CurveStudio.Problem.motion }
                        try draft.edit(.customNoise(amplitude:number(noiseAmount),frequency:number(noiseFrequency),seed:seed))
                    }
                }.disabled(selection.isEmpty).accessibilityIdentifier("curves.customNoise")
                Text("幅度用轨道单位；频率 0.01–240 Hz；种子为 0–2147483647 的整数。两端保持原值。")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(.top,6)
        }.accessibilityIdentifier("curves.segmentEditing")
    }

    private var tangents: some View {
        let a = handle(c1x,c1y) ?? CubicBezier.smooth.cp1
        let b = handle(c2x,c2y) ?? CubicBezier.smooth.cp2
        return VStack(alignment: .leading, spacing: 8) {
            CurveHandlePad(a: a, b: b) { first, second in
                c1x = String(first.x); c1y = String(first.y); c2x = String(second.x); c2y = String(second.y)
            }
            HStack {
                field("出 X", $c1x, "c1x"); field("出 Y", $c1y, "c1y")
                field("入 X", $c2x, "c2x"); field("入 Y", $c2y, "c2y")
            }
            Text("拖动蓝、绿手柄或输入精确值。X 取 0–1，Y 取 −1–2。作用于每个选帧到下一键的曲段；末键跳过。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("我的轨道组").font(.headline)
                Spacer()
                Menu("载入") {
                    ForEach(p.curveGroups ?? []) { group in
                        Button(group.name) { draft.load(group); sync() }
                    }
                }.disabled(p.curveGroups?.isEmpty != false)
            }
            TextField("轨道组名称", text: $name).textFieldStyle(.roundedBorder)
                .focused($typing).accessibilityIdentifier("curves.name")
            HStack {
                Button(replacing ? "更新组" : "保存新组") {
                    if replacing { askReplace = true } else { attempt { try draft.save(name) } }
                }.disabled(!canSave).accessibilityIdentifier("curves.save")
                Spacer()
                if let current = draft.state.name {
                    Button("删除「\(current)」", role: .destructive) { askRemove = true }
                        .lineLimit(1).accessibilityIdentifier("curves.remove")
                }
            }
            Text("保存轨道顺序、颜色、纵轴模式和当前选帧。点「应用」后，可在时间线左上角的筛选菜单重开。")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(12).animuseGlass(cornerRadius: 16)
    }

    private func preview() {
        attempt {
            switch operation {
            case .scale:
                let edit = CurveStudio.Edit.transform(anchor: try number(from), shift: try number(shift),
                    stretch: try number(stretch), gain: try number(gain), offset: try number(offset))
                try draft.edit(edit)
            case .direct: try draft.edit(.setValue(try number(value)))
            case .bezier:
                guard let first = handle(c1x,c1y), let second = handle(c2x,c2y) else { throw CurveStudio.Problem.handle }
                try draft.edit(.handles(first,second))
            }
        }
    }

    private func field(_ label: String, _ text: Binding<String>, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            TextField(label, text: text)
                .textFieldStyle(.roundedBorder).font(.callout.monospacedDigit())
                .keyboardType(.numbersAndPunctuation).focused($typing)
                .accessibilityLabel(label).accessibilityIdentifier("curves." + id)
        }
    }
    private func sync() {
        active = draft.state.lanes.first?.row
        name = draft.state.name ?? ""
    }
    private func repairActive() {
        if !lanes.contains(where: { $0.row == active }) { active = lanes.first?.row }
    }
    private func attempt(_ action: () throws -> Void) {
        typing = false
        do { try action() } catch { problem = error.localizedDescription }
    }
    private func readRange() throws -> ClosedRange<Double> {
        try CurveStudio.interval(number(from), number(to), in: p)
    }
    private func number(_ text: String) throws -> Double {
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let result = Double(token), result.isFinite else { throw CurveStudio.Problem.value }
        return result
    }
    private func handle(_ x: String, _ y: String) -> Vec2? {
        guard let x = try? number(x), let y = try? number(y), (0...1).contains(x), (-1...2).contains(y) else { return nil }
        return Vec2(x,y)
    }
}

private struct CurveChannelPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: CurveSession
    @State private var search = ""
    @State private var error = ""

    private var rows: [TimelineChannel] {
        if search.isEmpty { return draft.available }
        return draft.available.filter {
            CurveStudio.title($0, in: draft.state.project).localizedCaseInsensitiveContains(search) ||
            CurveStudio.external($0, in: draft.state.project).localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if !error.isEmpty { Text(error).foregroundStyle(.orange) }
                ForEach(rows) { row in
                    let chosen = draft.state.lanes.contains { $0.row == row }
                    Button {
                        do { try draft.toggle(row); error = "" }
                        catch let issue { error = issue.localizedDescription }
                    } label: {
                        HStack {
                            Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                            Text(CurveStudio.title(row, in: draft.state.project))
                            Spacer()
                            Text("\(row.track(in: draft.state.project)?.keys.count ?? 0) 键")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityValue(chosen ? "已选" : "未选")
                    .accessibilityIdentifier("curves.choose." + row.id)
                }
            }
            .navigationTitle("轨道 \(draft.state.lanes.count)/16")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "名称、属性或 camera:zoom")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("清空") { draft.state.lanes = []; draft.state.selected = []; error = "" }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("curves.channels.done")
                }
            }
        }
    }
}
