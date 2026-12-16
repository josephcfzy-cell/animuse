import SwiftUI

struct GroundedGaitSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var root: UUID?
    @State private var near: UUID?
    @State private var far: UUID?
    @State private var nearFoot: UUID?
    @State private var farFoot: UUID?
    @State private var nearArm: UUID?
    @State private var farArm: UUID?
    @State private var first: Int
    @State private var last: Int
    @State private var steps = 4
    @State private var left = false
    @State private var distance = 160.0
    @State private var ankleY = 169.0
    @State private var lift = 12.0
    @State private var bounce = 2.0
    @State private var overlap = 0.1
    @State private var swing = 20.0
    @State private var farLeads = false
    @State private var easedTravel = false
    @State private var autoReach = false
    @State private var repairContact = false
    @State private var balanceAssist = false
    @State private var review: GroundedGaitReview?
    @State private var job: Task<Void, Never>?
    @State private var problem = ""

    init(project: Project, selected: Bone?, time: Double) {
        let fps = min(240, max(1, project.frameRate))
        let limit = Int(min(999_999, max(0, project.duration)) * fps + 1e-8)
        let cursor = Int((min(999_999, max(0, time)) * fps).rounded())
        let start = min(max(0, limit - 4), max(0, cursor))
        let end = min(limit, start + max(16, Int((fps * 2).rounded())))
        _first = State(initialValue: start)
        _last = State(initialValue: end)
        _steps = State(initialValue: min(4, max(1, (end - start) / 4)))
        _root = State(initialValue: selected?.isIKTarget == false ? selected?.id : nil)
        _left = State(initialValue: selected?.rigFacing == .left)
    }

    private var limit: Int {
        Int(min(999_999, max(0, vm.project.duration)) * min(240, max(1, vm.project.frameRate)) + 1e-8)
    }

    private var spec: GroundedGaitSpec? {
        guard let root, let near, let far, near != far, last <= limit, last - first >= (easedTravel ? 6 : 4) * steps,
              distance > 0, lift > 0, bounce >= 0 else { return nil }
        return GroundedGaitSpec(root: root, nearShin: near, farShin: far, nearFoot: nearFoot, farFoot: farFoot,
                                first: first, last: last, distance: left ? -distance : distance, ankleY: ankleY,
                                steps: steps, lift: lift, bounce: bounce, overlap: overlap, nearArm: nearArm,
                                farArm: farArm, swing: nearArm == nil && farArm == nil ? 0 : swing,
                                farLeads:farLeads,easedTravel:easedTravel,autoReach:autoReach,repairContact:repairContact,balanceAssist:balanceAssist)
    }

    var body: some View {
        Form {
            if let review {
                summary(review)
            } else {
                Group {
                    skeleton
                    movement
                    style
                }
                .disabled(job != nil)
                Section {
                    if job != nil {
                        ProgressView("正在逐帧核对骨架…")
                        Button("停止预演", role: .cancel) { job?.cancel() }
                    } else {
                        Button(action: analyze) { Label("预演并列出落脚点", systemImage: "figure.walk.motion") }
                            .disabled(spec == nil)
                            .accessibilityIdentifier("gait.review")
                    }
                } footer: {
                    Text("匀速每步至少 4 帧；缓起缓停至少 6 帧。只在所选骨骼的空白通道区间生成普通关键帧。没有后续键时保留离场姿势。")
                }
            }
            if !problem.isEmpty { Text(problem).foregroundStyle(Theme.red) }
        }
        .navigationTitle("侧稿接地步态")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { job?.cancel() }
    }

    private var skeleton: some View {
        let bones = vm.project.orderedBones.filter { !$0.isIKTarget }
        let children = Set(root.map { vm.project.descendants(ofBone: $0) } ?? [])
        let branch = bones.filter { children.contains($0.id) }
        let candidates = branch.filter { $0.parentID != root }
        return Section {
            picker("移动根骨", "root", $root, bones)
                .onChange(of: root) { _, id in
                    near = nil; far = nil; nearFoot = nil; farFoot = nil; nearArm = nil; farArm = nil
                    left = vm.project.bone(id)?.rigFacing == .left
                }
            picker("近侧小腿", "near", $near, candidates).onChange(of: near) { _, _ in nearFoot = nil }
            picker("近侧脚骨", "nearFoot", $nearFoot, branch.filter { $0.parentID == near })
            picker("远侧小腿", "far", $far, candidates).onChange(of: far) { _, _ in farFoot = nil }
            picker("远侧脚骨", "farFoot", $farFoot, branch.filter { $0.parentID == far })
            DisclosureGroup("可选 · 反向摆臂") {
                picker("近侧上臂", "nearArm", $nearArm, branch)
                picker("远侧上臂", "farArm", $farArm, branch)
                if nearArm != nil || farArm != nil {
                    Slider(value: $swing, in: 1...60, step: 1)
                    Text("摆幅 \(Int(swing))°")
                }
            }
        } header: {
            Text("侧面原稿与两条腿链")
        } footer: {
            Text("小腿的父骨作为大腿。选从踝点发出的脚骨可在支撑期保留原稿鞋底角度，否则只锁踝点。已有挥手表演时不要选择该手臂。")
        }
    }

    private func picker(_ title: String, _ key: String, _ value: Binding<UUID?>, _ options: [Bone]) -> some View {
        let counts = Dictionary(grouping: options, by: \.name)
        return Picker(title, selection: value) {
            Text("未选").tag(nil as UUID?)
            ForEach(options) { bone in
                let suffix = (counts[bone.name]?.count ?? 0) > 1 ? " · " + String(bone.id.uuidString.prefix(5)) : ""
                Text(bone.name + suffix).tag(Optional(bone.id))
            }
        }
        .accessibilityIdentifier("gait." + key)
    }

    private var movement: some View {
        Section("走位 · 按工程帧率") {
            Stepper("起始帧 \(first)", value: $first, in: 0...max(0, limit - 4))
                .onChange(of: first) { old, new in last = min(limit, new + max(4, last - old)) }
            Stepper("结束帧 \(last)", value: $last, in: (first + 4)...max(first + 4, min(first + 2400, limit)))
            Stepper("步数 \(steps)", value: $steps, in: 1...128)
            Picker("侧稿朝向", selection: $left) {
                Text("向左").tag(true)
                Text("向右").tag(false)
            }.pickerStyle(.segmented)
            Button("按当前腿长估算距离与踝线", action: estimate)
                .disabled(near == nil || far == nil || near == far)
                .accessibilityIdentifier("gait.estimate")
            number("总距离 · px", $distance)
            number("世界踝线 Y · px", $ankleY)
        }
    }

    private var style: some View {
        Section {
            Picker("起步前支撑脚",selection:$farLeads) {
                Text("近脚").tag(false)
                Text("远脚").tag(true)
            }.pickerStyle(.segmented).accessibilityIdentifier("gait.lead")
            Picker("步态节奏",selection:$easedTravel) {
                Text("匀速").tag(false)
                Text("缓起缓停").tag(true)
            }.pickerStyle(.segmented).accessibilityIdentifier("gait.pacing")
            Text("节奏统一作用于根骨位移、落脚、摆臂和起伏，保持落脚点不滑移。")
                .font(.caption2).foregroundStyle(.secondary)
            number("抬脚 · px", $lift)
            number("身体起伏 · px", $bounce)
            Toggle("平衡辅助 · 有限横向补偿",isOn:$balanceAssist)
                .accessibilityIdentifier("gait.balanceAssist")
            if balanceAssist {
                Text("支撑期小幅修正根骨 X，保持首尾、脚印和腾空帧；两类累计越界距离均不恶化且至少一项改善才采用。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Toggle("修复滑步 · 支撑半帧",isOn:$repairContact)
                .accessibilityIdentifier("gait.repairContact")
            if repairContact {
                Text("仅为同一脚印的相邻支撑帧插入必要旋转键；复查不合格则拒绝写入，不改变走位与摆臂。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Toggle("自动调胯 · 双腿可达域",isOn:$autoReach)
                .accessibilityIdentifier("gait.autoReach")
            if autoReach {
                Text("保持世界脚印与水平节奏，只在两腿共同可达范围内微调根骨高度；最多短腿总长的 25%。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            LabeledContent("两脚交接", value: overlap.formatted(.percent.precision(.fractionLength(0))))
            Slider(value: $overlap, in: -0.35...0.35, step: 0.05)
        } header: {
            Text("步行与跑步")
        } footer: {
            Text("正数为双脚同时着地的步行，负数为有腾空期的跑步。踝线是小腿末端的世界坐标，不是画面底部。")
        }
    }

    private func number(_ title: String, _ value: Binding<Double>) -> some View {
        LabeledContent(title) {
            TextField(title, value: value, format: .number.precision(.fractionLength(0...3)))
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
        }
    }

    @ViewBuilder private func summary(_ draft: GroundedGaitReview) -> some View {
        let r = draft.report
        Section {
            LabeledContent("已验证", value: "\(r.frames) 帧 · \(r.keys) 个新键")
            LabeledContent("双支撑 / 腾空", value: "\(r.doubleSupport) / \(r.airborne) 帧")
            LabeledContent("最大踝点误差", value: String(format: "%.5f px", r.maxError))
            LabeledContent("支撑帧间中点抽检",value:"\(r.midpointChecks) 脚次 · 缺失 \(r.midpointMissing)")
            if r.midpointChecks > 0 {
                LabeledContent("最大踝/趾漂移",value:String(format:"%.4f px",r.maxMidpointDrift))
                if let f = r.worstMidpointAfterFrame {
                    LabeledContent("最大漂移位置",value:"F\(f)+0.5")
                }
                LabeledContent("最大脚骨角误差",value:String(format:"%.4f°",r.maxMidpointFootAngle))
            }
            if let before = r.driftBeforeRepair {
                LabeledContent("修复滑步",value:"\(r.repairedMidpoints) 脚次 · \(r.repairKeys) 个半帧键")
                LabeledContent("修复前 → 后",value:String(format:"%.4f → %.4f px",before,r.maxMidpointDrift))
            }
            if draft.spec.autoReach {
                LabeledContent("自动调胯",value:String(format:"%d 帧 · %.3f px",r.adjustedFrames,r.maxRootAdjustment))
            }
            LabeledContent("起步支撑 / 节奏",value:(draft.spec.farLeads ? "远脚" : "近脚")+" / "+(draft.spec.easedTravel ? "缓起缓停" : "匀速"))
            let elapsed = draft.result.frameClock.seconds(draft.spec.last)-draft.result.frameClock.seconds(draft.spec.first)
            LabeledContent("平均步频 / 步距",value:String(format:"%.1f 步/秒 · %.1f px",Double(draft.spec.steps)/elapsed,abs(draft.spec.distance)/Double(draft.spec.steps)))
            Button("确认写入") {
                do {
                    guard let spec else { throw GroundedGaitError.stale }
                    try vm.commitGroundedGait(draft, matching: spec)
                    dismiss()
                } catch { problem = error.localizedDescription; review = nil }
            }.accessibilityIdentifier("gait.commit")
            Button("返回修改", role: .cancel) { review = nil }
        } footer: {
            Text("已核对整数帧骨骼坐标，并抽检同一脚印相邻帧的中点；不是连续零滑步证明。自绘鞋底、蒙版、图层动画与摄影机仍需在画布复查。")
        }
        Section {
            let b = r.balance
            if let assist = r.balanceAssistSummary {
                Text(assist).font(.caption).foregroundStyle(.secondary)
            }
            LabeledContent("参与骨段 / 重心缺失帧",value:"\(b.segmentCount) / \(b.missingCenters)")
            LabeledContent("支撑帧",value:"\(b.supportedFrames)")
            LabeledContent("静态越界 / 有效帧",value:"\(b.staticOutside) / \(b.staticChecks)")
            if let m = b.worstStatic {
                LabeledContent("静态最小余量",value:String(format:"%+.3f px",m.value)+" @F\(m.frame)")
            }
            LabeledContent("外推越界 / 有效帧",value:"\(b.dynamicOutside) / \(b.dynamicChecks)")
            if let m = b.worstDynamic {
                LabeledContent("外推最小余量",value:String(format:"%+.3f px",m.value)+" @F\(m.frame)")
            }
        } header: {
            Text("侧面重心代理 · 支撑评估")
        } footer: {
            Text("等线密度骨段，支撑区取着地踝至趾的水平范围；缺少脚骨时取踝点。外推参考重力 600 px/s²，负余量仅提示越界，不判定跌倒、不改变动画，也不是人体动力学验收。")
        }
        Section("着地帧 · 世界脚印") {
            ForEach(r.contacts.indices, id: \.self) { i in
                let c = r.contacts[i]
                LabeledContent("\(c.near ? "近" : "远") · \(c.first)–\(c.last) 帧",
                               value: String(format: "X %.1f · Y %.1f", c.position.x, c.position.y))
            }
        }
    }

    private func estimate() {
        guard let near, let far else { return }
        do {
            let hint = try GroundedGaitEstimate(project: vm.project, near: near, far: far, frame: first)
            distance = hint.step * Double(steps); ankleY = hint.y; lift = hint.lift; bounce = hint.bounce
            problem = ""
        } catch { problem = error.localizedDescription }
    }

    @MainActor private func analyze() {
        guard let spec, job == nil else { return }
        let source = vm.project
        problem = ""
        job = Task { @MainActor in
            defer { job = nil }
            let work = Task.detached(priority: .userInitiated) {
                try GroundedGaitReview(project: source, spec: spec)
            }
            do {
                let result = try await withTaskCancellationHandler(operation: { try await work.value },
                                                                  onCancel: { work.cancel() })
                if !Task.isCancelled { review = result }
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }
}
