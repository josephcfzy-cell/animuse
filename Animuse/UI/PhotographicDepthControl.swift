import SwiftUI

struct PhotographicDepthControl: View {
    @EnvironmentObject private var vm: AppModel
    @State private var open = false
    @State private var f = "50"
    @State private var aperture = "2.8"
    @State private var sensor = "36"
    @State private var errorMessage = ""
    @State private var keyEase = Easing.easeInOut
    @State private var blades = -1
    @State private var angle = 0.0
    @State private var squeeze = 1.0
    private var saved: PhotographicDefocus? { vm.project.camera.multiplane?.photoDefocus }
    private var footprint: CineIris.Footprint {
        CineIris(blades:blades,angle:angle,squeeze:squeeze).footprint()
    }

    var body: some View {
        DisclosureGroup(isExpanded:$open) {
            VStack(alignment:.leading, spacing:8) {
                field("焦距 mm", "50", $f)
                field("光圈 f/", "2.8", $aperture)
                field("感光面宽 mm", "36", $sensor)
                Picker("焦外光斑", selection:$blades) {
                    Text("原高斯").tag(-1)
                    Text("圆形").tag(0)
                    ForEach(3...11,id:\.self) { n in Text("\(n) 片叶片").tag(n) }
                }.pickerStyle(.menu).accessibilityIdentifier("photoDepth.blades")
                if blades >= 0 { pupilControls }
                if let saved { keyControls(saved) }
                Text(blades < 0
                     ? "按镜头和对焦距离计算离焦圆，再用等方差高斯近似。"
                     : (!CompositeMaskGraph.sources(in:vm.project.layers).isEmpty
                         ? "画布预览为裁切后虚化近似。原生光栅导出对每条入瞳光线重新合成蒙版，Web 和 SVG 不支持。"
                         : "同距图层先合成，再按入瞳形状采样虚化。图示为采样位置，不改变画幅视角。计算量高于高斯。"))
                    .font(.footnote).foregroundStyle(.secondary)
                if !errorMessage.isEmpty { Text(errorMessage).foregroundStyle(.orange) }
                HStack {
                    Button("应用镜头") { applyLens() }.accessibilityIdentifier("photoDepth.apply")
                    if saved != nil {
                        Button("恢复传统景深") { commit([.legacy]) }
                    }
                }.buttonStyle(.bordered)
            }.padding(.top,5)
        } label: {
            Label(saved == nil ? "按摄影镜头计算离焦…" : "已应用摄影景深", systemImage:"camera.aperture")
        }
        .onChange(of:open) { _, state in if state { load(saved) } }
        .onChange(of:saved) { _, x in if open { load(x) } }
    }

    private func field(_ title:String, _ placeholder:String, _ value:Binding<String>) -> some View {
        HStack {
            Text(title)
            TextField(placeholder,text:value).multilineTextAlignment(.trailing)
                .keyboardType(.decimalPad).accessibilityLabel(title)
        }
    }
    private func effectiveAperture(_ lens:PhotographicDefocus) -> Double {
        if vm.project.camera.smartChannels?.contains(where:{ $0.property == .cameraIris }) == true,
           let sampled = vm.pose.depthPlanes?.resolvedLens.photoDefocus { return sampled.fNumber(at:vm.currentTime) }
        return lens.fNumber(at:vm.currentTime)
    }
    private func keyControls(_ lens:PhotographicDefocus) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(String(format:"播放头 · 实际光圈 f/%.2f",effectiveAperture(lens)))
                .monospacedDigit().foregroundStyle(.secondary)
            HStack {
                Picker("出帧缓动",selection:$keyEase) {
                    ForEach(Easing.allCases.filter { $0 != .bezier },id:\.self) { e in
                        Text(e.displayName).tag(e)
                    }
                }.pickerStyle(.menu)
                Button("写入光圈帧") {
                    guard let value=number(aperture) else { errorMessage="请先输入光圈数值。";return }
                    commit([.apertureKey(time:vm.currentTime,fNumber:value,ease:keyEase)])
                }.buttonStyle(.bordered).accessibilityIdentifier("photoDepth.key")
            }
            if let track=lens.irisStops {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack {
                        ForEach(track.keys) { k in
                            Button(String(format:"%.3fs · f/%.2f",k.time,k.value)) {
                                vm.pause();vm.scrub(to:k.time);aperture=String(k.value);keyEase=k.easing
                            }.contextMenu {
                                Button("删除光圈帧",role:.destructive) { commit([.removeApertureKey(time:k.time)]) }
                            }
                        }
                    }
                }
                Text("点帧可跳转，长按可删除。写键后，静态光圈只在删完最后一帧后恢复。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    private var pupilControls: some View {
        HStack(spacing:10) {
            Canvas { context,size in
                let scale = min(size.width,size.height) / 3
                for pt in footprint.taps {
                    let p = CGPoint(x:size.width/2 + CGFloat(pt.x)*scale, y:size.height/2 + CGFloat(pt.y)*scale)
                    let rect = CGRect(x:p.x-2.5,y:p.y-2.5,width:5,height:5)
                    context.fill(Path(ellipseIn:rect), with:.color(.accentColor))
                }
            }.frame(width:64,height:64).accessibilityHidden(true)
            VStack(alignment:.leading,spacing:4) {
                Text(String(format:"叶片角度 %.0f°",angle)).monospacedDigit()
                Slider(value:$angle,in:-180...180,step:1)
                    .accessibilityLabel("叶片角度").accessibilityIdentifier("photoDepth.angle")
                Text(String(format:"光斑宽高比 %.2f",squeeze)).monospacedDigit()
                Slider(value:$squeeze,in:0.5...2.0,step:0.05)
                    .accessibilityLabel("光斑宽高比").accessibilityIdentifier("photoDepth.squeeze")
            }
        }
    }
    private func load(_ x: PhotographicDefocus?) {
        errorMessage = ""
        f = String(x?.focalMM ?? 50)
        aperture = String(x?.fNumber ?? 2.8)
        sensor = String(x?.sensorMM ?? 36)
        blades = x?.iris?.blades ?? -1
        angle = x?.iris?.angle ?? 0
        squeeze = x?.iris?.squeeze ?? 1
    }
    private func number(_ s:String) -> Double? { Double(s.replacingOccurrences(of:",",with:".")) }
    private func applyLens() {
        guard let a=number(f),let b=number(aperture),let c=number(sensor) else {
            errorMessage="请填入有效数字。";return
        }
        if blades < 0 {
            commit([.lens(focalMM:a,fNumber:b,sensorMM:c),.gaussian])
        } else {
            do {
                var p = vm.project
                try PhotographicDepthEdit.setLens(focal:a,aperture:b,sensor:c,
                    iris:CineIris(blades:blades,angle:angle,squeeze:squeeze),in:&p)
                if p != vm.project { vm.pause();vm.mutate(label:"摄影景深",coalesce:0) { $0=p } }
                errorMessage = ""
            } catch { errorMessage = error.localizedDescription }
        }
    }
    /// Lens calibration and pupil change either commit together or not at all.
    private func commit(_ edits:[PhotographicDepthEdit.Edit]) {
        do {
            var p = vm.project
            for edit in edits { try PhotographicDepthEdit.apply(edit,in:&p) }
            if p != vm.project { vm.pause();vm.mutate(label:"摄影景深",coalesce:0) { $0=p } }
            errorMessage=""
        } catch { errorMessage=error.localizedDescription }
    }
}
