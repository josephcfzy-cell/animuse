import SwiftUI
import UIKit

/// These colours belong to named vertices of the *same* shape, not to
/// additional vector objects or a transparent raster layer.
struct PointColorSheet: View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID:UUID
    @State private var shape = 0
    @State private var selected = Set<Int>()
    @State private var hex = "#FF9660"
    @State private var strength = 100.0
    @State private var epoch:UUID?
    @State private var revision = 0
    @State private var proposed:PointColorReview?
    @State private var problem = ""

    private var choices:[Int] {
        guard let art = vm.project.layer(layerID)?.art else { return [] }
        return art.shapes.indices.filter { PointColors.permits(art.shapes[$0]) }
    }
    private var sample:VectorShape? {
        guard let art = vm.project.layer(layerID)?.vectorArt(at:vm.currentTime,samplingPaint:false),
              art.shapes.indices.contains(shape), choices.contains(shape) else { return nil }
        return art.shapes[shape]
    }
    private var swatch:PointColors.Swatch {
        .init(hex:hex.trimmingCharacters(in:.whitespacesAndNewlines).uppercased(),strength:strength/100)
    }

    var body:some View {
        NavigationStack {
            Form {
                if let sample {
                    Section("选择轮廓节点") {
                        Picker("形状",selection:$shape) {
                            ForEach(choices,id:\.self) { n in Text("形状 \(n)").tag(n) }
                        }.accessibilityIdentifier("pointColors.shape")
                        patch(sample,active:selected,tap:toggle)
                            .accessibilityIdentifier("pointColors.selectInShape")
                        HStack {
                            ForEach(Array((PointColors.anchors(sample) ?? []).indices),id:\.self) { i in
                                let existing = sample.pointColors?.vertices[i]
                                Button { toggle(i) } label: {
                                    VStack(spacing:4) {
                                        Text("节点 \(i)").font(.caption.weight(.medium))
                                        Circle().fill(rgb(existing?.hex ?? sample.fillHex)).frame(width:14,height:14)
                                        Text(existing.map { "\(($0.strength*100).formatted(.number.precision(.fractionLength(0))))%" } ?? "原色")
                                            .font(.caption2)
                                    }
                                    .frame(maxWidth:.infinity)
                                }
                                .buttonStyle(.bordered)
                                .tint(selected.contains(i) ? Theme.accent : Theme.blue)
                                .accessibilityAddTraits(selected.contains(i) ? [.isSelected] : [])
                                .accessibilityIdentifier("pointColors.vertex.\(i)")
                            }
                        }
                    }
                    Section {
                        HStack {
                            TextField("#RRGGBB",text:$hex).textInputAutocapitalization(.characters).autocorrectionDisabled()
                                .keyboardType(.asciiCapable).monospaced().accessibilityIdentifier("pointColors.hex")
                            ColorPicker("选择点色",selection:Binding(get:{
                                rgb(swatch.valid ? swatch.hex : "#777777")
                            },set:{ hue in
                                let ui = UIColor(hue)
                                guard let srgb = CGColorSpace(name:CGColorSpace.sRGB),
                                      let converted = ui.cgColor.converted(to:srgb,intent:.relativeColorimetric,options:nil),
                                      let c = converted.components, c.count >= 3 else { return }
                                hex = HexColor.format(r:Double(c[0]),g:Double(c[1]),b:Double(c[2]),a:1)
                            }),supportsOpacity:false)
                            .labelsHidden()
                            .accessibilityIdentifier("pointColors.swatch")
                        }
                        HStack {
                            Text("强度")
                            Slider(value:$strength,in:1...100,step:1)
                                .accessibilityLabel("点色强度")
                                .accessibilityIdentifier("pointColors.strength")
                            Text("\(Int(strength))%").monospacedDigit()
                        }
                        Button("预览上色") { prepare(clear:false) }
                            .disabled(selected.isEmpty || !swatch.valid)
                            .accessibilityIdentifier("pointColors.preview")
                        Button("预览清除所选点色") { prepare(clear:true) }
                            .disabled(!selected.contains { i in
                                guard let values = sample.pointColors?.vertices, values.indices.contains(i) else { return false }
                                return values[i] != nil
                            })
                            .accessibilityIdentifier("pointColors.clearPreview")
                    } footer: {
                        Text("点色只混合形状内部的颜色，不改线条、透明度或节点动画。选中多个点可一次设色。")
                    }
                } else {
                    Text("这个图层没有适用的凸三角形或四边形。点色填充暂不支持曲线、洞、渐变或变形网格。")
                }
                if let proposed {
                    Section("改变 \(proposed.changed) 个节点") {
                        HStack {
                            VStack { Text("原画"); patch(proposed.before) }
                            VStack { Text("应用后"); patch(proposed.after) }
                        }.font(.caption)
                        Button("应用到画布") {
                            do { try vm.commitPointColors(proposed); dismiss() }
                            catch { problem = error.localizedDescription }
                        }
                        .accessibilityIdentifier("pointColors.commit")
                        Button("取消预览",role:.cancel) { self.proposed = nil }
                    }
                }
                if !problem.isEmpty { Text(problem).foregroundStyle(.orange) }
            }
            .navigationTitle("点色填充")
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } } }
            .onAppear {
                vm.pause(); epoch = vm.documentEpoch; revision = vm.revision; shape = choices.first ?? 0
            }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
            .onChange(of:shape) { _,_ in selected = []; reset() }
            .onChange(of:hex) { _,_ in reset() }
            .onChange(of:strength) { _,_ in reset() }
        }
    }

    private func rgb(_ value:String) -> Color {
        let color = HexColor.parse(value)
        return Color(red:color.r,green:color.g,blue:color.b)
    }

    private func reset() { proposed = nil; problem = "" }

    private func toggle(_ i:Int) {
        if !selected.insert(i).inserted { selected.remove(i) }
        reset()
    }

    private func prepare(clear:Bool) {
        guard let epoch else { return }
        do {
            proposed = try vm.previewPointColors(layer:layerID,shape:shape,vertices:selected.sorted(),
                pigment:clear ? nil : swatch,epoch:epoch,revision:revision)
            problem = ""
        } catch { proposed = nil; problem = error.localizedDescription }
    }

    private func patch(_ shape:VectorShape, active:Set<Int> = [], tap:((Int)->Void)? = nil) -> some View {
        GeometryReader { proxy in
            let box = VectorArt.computeBounds([shape])
            let k = min(max(1,Double(proxy.size.width)-38)/max(1,box.width),
                        max(1,Double(proxy.size.height)-38)/max(1,box.height))
            let offset = Vec2(Double(proxy.size.width)/2-k*box.center.x,Double(proxy.size.height)/2-k*box.center.y)
            let transform = AffineTransform.translation(offset)*AffineTransform.scale(k,k)
            let vertices = (PointColors.anchors(shape) ?? []).map(transform.apply)
            Canvas { context,_ in
                var p = shape
                p.commands = VectorArt.transformed(shape.commands,by:transform)
                p.strokeWidth *= k
                context.withCGContext { VectorRasterizer.draw(p,in:$0) }
                if tap != nil {
                    for i in vertices.indices {
                        let v = vertices[i], r = active.contains(i) ? 6.0 : 4.0
                        let dot = Path(ellipseIn:CGRect(x:v.x-r,y:v.y-r,width:2*r,height:2*r))
                        context.fill(dot,with:.color(active.contains(i) ? .orange : .white))
                        context.stroke(dot,with:.color(.black.opacity(0.7)),lineWidth:1)
                    }
                }
            }
            .background(Theme.card,in:RoundedRectangle(cornerRadius:10))
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { event in
                let point = Vec2(Double(event.location.x),Double(event.location.y))
                if let i = vertices.indices.min(by:{ vertices[$0].distance(to:point) < vertices[$1].distance(to:point) }),
                   vertices[i].distance(to:point) <= 20 { tap?(i) }
            })
        }
        .frame(height:tap == nil ? 108 : 156)
        .accessibilityLabel(tap == nil ? "填充预览" : "逐点混色预览；也可用下方节点按钮。")
    }
}
