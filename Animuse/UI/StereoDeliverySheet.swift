import SwiftUI
import CoreGraphics

/// A nondestructive monitor: all four views use one timeline position. The
/// fourth camera is a workspace orbit, never written to the shot's keyframes.
struct StereoDeliverySheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var job = StereoDelivery(settings: StereoSettings())
    @State private var ready = false
    @State private var yaw = 24.0
    @State private var pitch = -12.0
    @State private var dolly = 0.0
    @State private var showCalibration = false
    @State private var probe: StereoProbe?
    @State private var orbitGate: StereoGate?
    @State private var time = 0.0
    @State private var mode = 0
    @State private var rangeOn = false
    @State private var lower = "0"
    @State private var upper = "0"
    @State private var views: [CGImage?] = []
    @State private var orbitError: String?
    @State private var issue: String?
    @State private var previewError: String?
    @State private var loading = false
    @State private var exportID: UUID?

    private var busy: Bool {
        vm.exportTask != nil || vm.renderQueue.isRunning || vm.isRecording || vm.filmInstallationInProgress
    }
    private var last: Int { max(0, ((try? job.frameCount(vm.project)) ?? 1) - 1) }
    private var rate: Double {
        let r = job.standard.rate(vm.project)
        return Double(r.numerator) / Double(r.denominator)
    }
    private var frame: Int { min(last, max(0, Int(floor(time * rate + 1e-7)))) }

    private var review: Result<StereoDelivery, Error> {
        Result {
            var value = job
            if rangeOn {
                guard let first = Int(lower), let last = Int(upper) else { throw StereoDelivery.Problem.range }
                value.first = first; value.last = last
            }
            _ = try value.plan(vm.project)
            return value
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                monitor.disabled(busy)
                rig.disabled(busy)
                delivery.disabled(busy)
                confirm
            }
            .navigationTitle("立体摄影机")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .onAppear {
                guard !ready else { return }
                if vm.isPlaying { vm.pause() }
                if let saved = vm.project.camera.multiplane?.stereo { job.settings = saved }
                time = vm.currentTime; upper = String(last); ready = true
            }
            .onChange(of: vm.documentEpoch) { _, _ in dismiss() }
            .onChange(of: job.standard) { _, new in
                if new != .project { job.scale = 1 }
                if new.interlaced { job.output = .tiff }
                lower = "0"; upper = String(last)
            }
            .onChange(of: job.output) { _, new in
                if new == .mov {
                    job.channels = false; job.transparent = false
                    if job.settings.layout == .pair { job.settings.layout = .sideBySide }
                } else { job.includeAudio = false }
            }
            .task(id: previewKey) { await refresh() }
        }
    }

    private var monitor: some View {
        Section {
            Picker("监看", selection: $mode) {
                Text("四视图").tag(0); Text("双眼").tag(1); Text("合成").tag(2)
            }.pickerStyle(.segmented)
            Group {
                if views.count == 5 {
                    if mode == 2 { tile(4, Self.monitorLayout(job.settings.layout).title) }
                    else {
                        HStack { tile(0, "左通道"); tile(1, "右通道") }
                        if mode == 0 { HStack { tile(2, "主镜头"); tile(3, "自由环绕") } }
                    }
                } else if let previewError {
                    Text(previewError).foregroundStyle(.red)
                } else {
                    Color.clear.frame(height: 110)
                }
            }.overlay { if loading { ProgressView() } }
            Stepper("输出帧 \(frame) / \(last)", value: Binding(
                get: { frame }, set: { time = Double($0) / rate }
            ), in: 0...last).monospacedDigit()
            if last > 0 {
                Slider(value: Binding(get: { Double(frame) }, set: { time = $0.rounded() / rate }),
                       in: 0...Double(last), step: 1).accessibilityLabel("同步选择预览帧")
            }
            if mode == 0 {
                slider("环绕", $yaw, -70...70, 1, "°")
                slider("俯仰", $pitch, -55...55, 1, "°")
                slider("推轨", $dolly, Camera3DEdit.Channel.dolly.range, 0.25, "m")
                Button("复位环绕镜头") { yaw = 24; pitch = -12; dolly = 0 }
                    .accessibilityIdentifier("stereo.orbit.reset")
                if let shot = probe?.gate, let orbitGate {
                    StereoGateMap(shot: shot, orbit: orbitGate)
                        .opacity(loading ? 0 : 1).accessibilityHidden(loading)
                }
            }
            if let probe {
                DisclosureGroup("校准双眼视差", isExpanded: $showCalibration) {
                    Text(probe.summary).font(.footnote.monospacedDigit()).textSelection(.enabled)
                        .opacity(loading ? 0 : 1).accessibilityHidden(loading)
                }.accessibilityIdentifier("stereo.disparity")
            }
        } footer: {
            Text("四个窗口同步取样。环绕和推轨只影响右下窗口，不写入关键帧。工程镜头网格按各眼重新计算顶点和遮挡。预览为缩小的原画幅，不含制式转换或隔行合场。")
        }
    }

    private func tile(_ i: Int, _ title: String) -> some View {
        VStack(spacing: 4) {
            if let image = views[i] {
                Image(decorative:image,scale:1).resizable().scaledToFit()
                    .frame(maxWidth:.infinity,maxHeight:mode == 2 ? 290 : 152)
                    .background(Color.black).clipShape(RoundedRectangle(cornerRadius:8))
            } else if i == 3, let orbitError {
                Text(orbitError).font(.caption).foregroundStyle(.secondary).padding(6)
            } else {
                Color.clear.frame(height:72)
            }
            Text(title).font(.caption)
        }
    }

    private func slider(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                        _ step: Double, _ unit: String) -> some View {
        HStack {
            Text(name).font(.subheadline)
            Slider(value: value, in: range, step: step).accessibilityLabel(name)
            Text(String(format: step == 0.25 ? "%.2f" : step < 1 ? "%.1f" : "%.0f", value.wrappedValue) + unit)
                .font(.caption.monospacedDigit()).frame(minWidth: 55, alignment: .trailing)
        }
    }

    private var rig: some View {
        Section {
            slider("眼距", $job.settings.baselineMM, 0...400, 1, "mm")
            slider("零视差", $job.settings.convergenceM, 2...100, 0.1, "m")
            Picker("布局", selection: $job.settings.layout) {
                ForEach(StereoLayout.allCases) { Text($0.title).tag($0) }
            }.accessibilityIdentifier("stereo.layout")
            Toggle("互换左右眼", isOn: $job.settings.swapEyes)
            if Set(vm.project.planeDistances().values).count < 2 && !vm.project.isPerspectiveCamera && !vm.project.layers.contains(where:{ $0.planeTravel != nil }) {
                Text("当前使用单一深度。请到「属性 → 多平面与景深」分别设置前后图层距离，否则双眼可能完全相同。")
                    .font(.caption).foregroundStyle(.orange)
            }
            Button("保存立体设置到工程") {
                do { try vm.saveStereo(job.settings.edit); issue = nil }
                catch { issue = error.localizedDescription }
            }.accessibilityIdentifier("stereo.save")
            .disabled(vm.project.camera.multiplane?.stereo == job.settings && vm.project.camera.multiplane?.enabled == true)
            if vm.project.camera.multiplane?.stereo != nil {
                Button("清除已保存设置", role: .destructive) {
                    do { try vm.saveStereo(.clear); job.settings = StereoSettings(); issue = nil }
                    catch { issue = error.localizedDescription }
                }
            }
        } header: { Text("镜头与眼序") } footer: {
            Text("保存将开启多平面，可能改变前后层的遮挡顺序。清除保留多平面。零视差沿镜头光轴测量；眼距为 0 时两眼完全重合。")
        }
    }

    private var delivery: some View {
        Section("本机输出") {
            Picker("文件", selection: $job.output) {
                ForEach(StereoOutput.allCases) { Text($0.title).tag($0) }
            }.accessibilityIdentifier("stereo.file")
            Picker("制式", selection: $job.standard) {
                ForEach(StereoStandard.allCases) { Text($0.title).tag($0) }
            }.accessibilityIdentifier("stereo.standard")
            if job.standard == .project {
                Picker("尺寸", selection: $job.scale) {
                    Text("50%").tag(0.5); Text("75%").tag(0.75); Text("100%").tag(1.0)
                }.pickerStyle(.segmented)
            } else {
                Text("每眼为 4:3 标清，等比适配后补边。更换制式将重置帧号范围。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if job.output == .tiff {
                Toggle("另存 R、G、B、Alpha 灰度通道", isOn: $job.channels)
                Toggle("去除画布底色和渐变", isOn: $job.transparent)
            } else {
                Toggle("包含已应用的双声道混音", isOn: $job.includeAudio)
                    .accessibilityIdentifier("stereo.audio")
                if job.includeAudio {
                    Text("读取本工程的 48 kHz 双声道 PCM16 WAV。按首末帧截取，尾部不足补静音；选区完全没有声音素材时停止。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle("指定首末帧", isOn: $rangeOn)
            if rangeOn {
                LabeledContent("首帧") {
                    TextField("0", text: $lower).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                LabeledContent("末帧（含）") {
                    TextField(String(last), text: $upper).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                Button("只输出预览帧") { lower = String(frame); upper = lower }
            }
        }
    }

    @ViewBuilder private var confirm: some View {
        Section {
            switch review {
            case .failure(let error):
                Text(error.localizedDescription).foregroundStyle(.red)
            case .success(let value):
                if let plan = try? value.plan(vm.project) {
                    Text("\(plan.width) × \(plan.height) · 帧 \(plan.range.lowerBound)…\(plan.range.upperBound - 1)")
                        .font(.subheadline.monospacedDigit())
                    Text(job.output == .tiff ? "共 \(plan.images) 张 TIFF，直通 Alpha。ZIP 内含制式与帧率说明。"
                         : "逐行 JPEG · \(plan.images) 帧。透明区域衬黑，不是空间视频或双轨 MV-HEVC。")
                    Text(value.includeAudio
                         ? "本机文件包含已应用的声音；不会自动分享或修改工程。"
                         : "只生成本机文件，不含声音；不会自动分享或修改工程。").font(.caption)
                    Button("确认并导出") {
                        do { issue = nil; exportID = try vm.startStereoDelivery(value) }
                        catch { issue = error.localizedDescription }
                    }.accessibilityIdentifier("stereo.confirm").disabled(busy)
                }
            }
            if let issue { Text(issue).foregroundStyle(.red) }
            if let exportID, exportID == vm.exportEpoch {
                if let p = vm.exportProgress {
                    ProgressView(value: p)
                    Button("取消导出", role: .destructive) { vm.cancelExport() }
                }
                if let message = vm.exportMessage { Text(message).font(.footnote) }
                if let url = vm.exportResult {
                    ShareLink(item: url) { Label("保存或分享", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("stereo.share")
                }
            }
        }
    }

    private struct Monitor: Hashable {
        var settings: StereoSettings
        var yaw, pitch, dolly, seconds: Double
        var transparent: Bool
        var mode: Int
        var revision: Int
        var active: Bool
    }

    private var previewKey: Monitor {
        Monitor(settings: job.settings, yaw: yaw, pitch: pitch, dolly: dolly, seconds: Double(frame) / rate,
                transparent:job.transparent,mode:mode,revision:vm.revision,active: ready && !busy)
    }

    @MainActor private func refresh() async {
        let key = previewKey
        guard key.active else { probe = nil; orbitGate = nil; loading = false; return }
        loading = true; previewError = nil
        do {
            try await Task.sleep(nanoseconds: 220_000_000)
            let scene = try job.snapshot(vm.project)
            let task = Task.detached(priority: .userInitiated) { try Self.readbacks(scene, key) }
            let images = try await withTaskCancellationHandler(operation: {
                try await task.value
            }, onCancel: { task.cancel() })
            try Task.checkCancellation()
            guard key == previewKey else { return }
            views = images.images; orbitError = images.orbitIssue
            probe = images.probe; orbitGate = images.orbitGate; loading = false
        } catch is CancellationError { return }
        catch {
            guard !Task.isCancelled, key == previewKey else { return }
            loading = false; views = []; probe = nil; orbitGate = nil; previewError = error.localizedDescription
        }
    }

    private nonisolated static func monitorLayout(_ layout:StereoLayout) -> StereoLayout {
        [.rows,.columns,.checker].contains(layout) ? layout : .anaglyph
    }
    private nonisolated static func readbacks(_ project: Project, _ key: Monitor) throws
        -> (images: [CGImage?], orbitIssue: String?, probe: StereoProbe?, orbitGate: StereoGate?) {
        try Task.checkCancellation()
        _ = try FrameDeliveryRecipe.frameCount(project)
        guard let renderer = Renderer.make() else { throw ExportError.noRenderer }
        let scale = min(1,560/max(project.canvasWidth,project.canvasHeight))
        let w = max(1,Int(project.canvasWidth*scale)), h = max(1,Int(project.canvasHeight*scale))
        renderer.prepare(project:project,streamingShotAssets:true)

        func read(_ p: Project) throws -> [UInt8] {
            try Task.checkCancellation()
            let pixels = try renderer.renderStereoBGRA(project:p,time:key.seconds,width:w,height:h)
            guard pixels.count == w*h*4 else { throw ExportError.renderFailed }
            return pixels
        }
        let left = try read(project.stereoView(.left)), right = try read(project.stereoView(.right))
        var samples: [[UInt8]?] = [left,right,nil,nil,nil]
        var orbitIssue: String?
        var orbitGate: StereoGate?
        if key.mode == 0 {
            samples[2] = try read(project)
            // A diagnostic orbit can cross the film gate independently of
            // production eyes. Preserve the three usable views in that case.
            do {
                let orbit = try project.stereoOrbit(yaw:key.yaw,pitch:key.pitch,dolly:key.dolly)
                samples[3] = try read(orbit)
                orbitGate = try? StereoProbe(orbit,at:key.seconds).gate
            } catch is CancellationError { throw CancellationError() }
            catch { orbitIssue = error.localizedDescription }
        } else if key.mode == 2 {
            samples[4] = try StereoDelivery.combine(left,right,width:w,height:h,layout:monitorLayout(key.settings.layout))
        }
        let info = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue))
        let images: [CGImage?] = try samples.map { raw in
            guard let raw else { return nil }
            guard let provider = CGDataProvider(data:Data(raw) as CFData),
                  let image = CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,
                    space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:info,provider:provider,decode:nil,
                    shouldInterpolate:true,intent:.defaultIntent) else { throw ExportError.renderFailed }
            return image
        }
        try Task.checkCancellation()
        return (images,orbitIssue,try? StereoProbe(project,at:key.seconds),orbitGate)
    }
}

/// +Z points up. Both wedges use a common metre scale and a 10 m optical
/// distance. A collapsed horizontal gate is possible when the shot rolls 90°.
private struct StereoGateMap: View {
    let shot: StereoGate
    let orbit: StereoGate

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Label("主镜头", systemImage: "circle.fill").foregroundStyle(.blue)
                Label("环绕", systemImage: "square.fill").foregroundStyle(.orange)
                Spacer()
                Text("俯视 · 上方 +Z").foregroundStyle(.secondary)
            }.font(.caption)
            Canvas { context, size in
                let points = [shot.origin, shot.left, shot.right, orbit.origin, orbit.left, orbit.right]
                let xs = points.map(\.x), zs = points.map(\.y)
                guard let x0 = xs.min(), let x1 = xs.max(), let z0 = zs.min(), let z1 = zs.max(),
                      x0.isFinite, x1.isFinite, z0.isFinite, z1.isFinite else { return }
                let scale = min(max(0, Double(size.width) - 18) / max(1, x1 - x0),
                                max(0, Double(size.height) - 18) / max(1, z1 - z0))
                func map(_ p: Vec2) -> CGPoint {
                    CGPoint(x:size.width / 2 + CGFloat((p.x - (x0+x1)/2) * scale),
                            y:size.height / 2 - CGFloat((p.y - (z0+z1)/2) * scale))
                }
                for (gate, color, round) in [(shot, Color.blue, true), (orbit, Color.orange, false)] {
                    let eye = map(gate.origin)
                    var wedge = Path()
                    wedge.move(to:eye); wedge.addLine(to:map(gate.left))
                    wedge.addLine(to:map(gate.right)); wedge.closeSubpath()
                    context.fill(wedge,with:.color(color.opacity(0.11)))
                    context.stroke(wedge,with:.color(color),lineWidth:1.25)
                    let marker = CGRect(x:eye.x-3.5,y:eye.y-3.5,width:7,height:7)
                    context.fill(round ? Path(ellipseIn:marker) : Path(marker),with:.color(color))
                }
            }.frame(height:112)
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(Text("镜头俯视图。主镜头深度 \(shot.origin.y, specifier: "%.2f") 米，环绕镜头深度 \(orbit.origin.y, specifier: "%.2f") 米。"))
    }
}
