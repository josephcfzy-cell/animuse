import SwiftUI
import UIKit

struct VectorBucketSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID: UUID
    @State private var seed: Vec2?
    @State private var color = "#F6A74C"
    @State private var gap = 0.0
    @State private var mode = VectorBucket.Mode.trace
    @State private var cutting = false
    @State private var trim = VectorTrim.Mode.tail
    @State private var tolerance = 4.0
    @State private var source: Viewport?
    @State private var preview: Viewport?
    @State private var compare = false
    @State private var proposed: Project?
    @State private var revision: Int?
    @State private var epoch: UUID?
    @State private var time: Double?
    @State private var message = ""

    private struct Viewport {
        let art: VectorArt
        var image: UIImage?
        var mapping = AffineTransform.identity
    }

    private var guidance: String {
        if cutting {
            switch trim {
            case .tail: return "点在线尾，移除从端点到第一个交点的整段。保留另一条线并在交点写入锚点。"
            case .cut: return "点在两个交点之间，只切除中间的线段。填色形状、动画和笔触特效受到保护。"
            case .weld: return "点选开口端点，接到容差内的另一条线；点选交叉处，给两条线加上重合的锚点。"
            }
        }
        switch mode {
        case .vector: return "闭合路径直接着色；相交路径生成独立边界，不跟随源线。需要跟随分界线请选「联动填色」。"
        case .seam: return "点在单条开放轮廓内，支持简单直边凹形或凸曲线。共 1–32 笔，多笔须已联动端点。只为色块临时闭合首尾，不改原线；间距超过 2 局部像素或轮廓交叉时色块暂隐。"
        case .ring: return "可在多个彼此分离的焊点闭环中选一个。只给点中的闭环着色，不补缝或增加锚点；该闭环失效时色块暂隐。"
        case .linked: return "点选无填充线稿中的一侧。直线或共线线段可贯穿凸曲线或简单多边形；单段二次、三次贝塞尔可贯穿凸多边形。须有两个明确交点。色块跟随节点动画，歧义帧暂隐。"
        case .bake: return "点选一个联动色块，转成不再跟随源线的独立闭合路径。已有节点动画时不支持。"
        case .trace: return "点按本层的空白区域，沿可见描边和色块边界新增可编辑的闭合路径。"
        case .visible: return "以播放头处可见的矢量轮廓为边界，写入选中层底部。图像、遮罩、遮挡和透视请用画面描摹。"
        case .canvas: return "从当前合成帧取样，含图片、文字和遮罩。选取未通向画面边缘的近似同色区域。结果加在本层上方；请把目标层置于素材之前。"
        case .recolor: return "点选本层最上方的实色填充，只更改这个形状，保留透明度、描边与节点动画。"
        case .swatch: return "将本层与点选处颜色、填充透明度相同的所有实色一起替换。不会修改渐变或其它图层。"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("工具",selection:$cutting) {
                        Text("填色").tag(false)
                        Text("修线").tag(true)
                    }.pickerStyle(.segmented).accessibilityIdentifier("bucket.tool")
                    if cutting {
                        Picker("操作",selection:$trim) {
                            ForEach(VectorTrim.Mode.allCases) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented).accessibilityIdentifier("bucket.trim")
                    } else {
                        Picker("填色方式",selection:$mode) {
                            ForEach(VectorBucket.Mode.allCases) { Text($0.title).tag($0) }
                        }.accessibilityIdentifier("bucket.mode")
                    }
                    if let source {
                        editor(source)
                        if let seed {
                            Text(String(format:"局部坐标 %.1f，%.1f   ·   %.3f 秒",seed.x,seed.y,vm.currentTime))
                                .font(.footnote.monospacedDigit())
                        }
                        if preview != nil {
                            Toggle("对比原图",isOn:$compare).accessibilityIdentifier("bucket.before")
                        }
                    }
                    if cutting {
                        Text(String(format:"选取容差 %.1f px",tolerance))
                        Slider(value:$tolerance,in:0.5...16,step:0.5).accessibilityLabel("选取容差")
                    } else {
                        if mode != .bake {
                            ColorPicker("填色",selection:Binding(get:{ Color(hexString:color) },set:{ color = $0.hexString }),
                                        supportsOpacity:false)
                        }
                        if mode.takesGap {
                            Text("补缝 \(Int(gap)) px")
                            Slider(value:$gap,in:0...16,step:1).accessibilityLabel("补缝距离")
                        }
                    }
                } footer: { Text(guidance) }
                Section {
                    Button(cutting ? "预演修线" : "预演填色") { prepare() }
                        .disabled(seed == nil || source == nil).accessibilityIdentifier("bucket.preview")
                    if proposed != nil {
                        Button(cutting ? "应用修线" : "应用填色") { apply() }
                            .accessibilityIdentifier("bucket.apply")
                    }
                    if !message.isEmpty { Text(message).font(.footnote) }
                }
            }
            .navigationTitle("矢量填色与修线")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } } }
        }
        .onAppear { refresh() }
        .onChange(of:mode) { _,_ in refresh() }
        .onChange(of:cutting) { _,_ in refresh() }
        .onChange(of:trim) { _,_ in clear() }
        .onChange(of:color) { _,_ in clear() }
        .onChange(of:gap) { _,_ in clear() }
        .onChange(of:tolerance) { _,_ in clear() }
        .onChange(of:vm.revision) { _,_ in refresh() }
        .onChange(of:vm.documentEpoch) { _,_ in refresh() }
        .onChange(of:vm.currentTime) { _,_ in refresh() }
    }

    private func clear() {
        preview = nil; proposed = nil; compare = false
        revision = nil; epoch = nil; time = nil; message = ""
    }
    private func refresh() {
        clear(); seed = nil; source = nil
        do { source = try viewport(vm.project) }
        catch { message = error.localizedDescription }
    }
    private func viewport(_ p:Project) throws -> Viewport {
        guard let layer = p.layer(layerID), layer.kind == .vector else { throw VectorBucket.Problem.input }
        if !cutting && mode == .visible {
            return Viewport(art:try VectorBucket.visibleArt(layerID:layerID,time:vm.currentTime,in:p))
        }
        if !cutting && mode == .canvas {
            let frame = try BucketCanvas.capture(layerID:layerID,time:vm.currentTime,in:p)
            let info = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue))
            guard let provider = CGDataProvider(data:Data(frame.pixels) as CFData),
                  let image = CGImage(width:frame.width,height:frame.height,bitsPerComponent:8,bitsPerPixel:32,
                                      bytesPerRow:4*frame.width,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:info,
                                      provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
            else { throw VectorBucket.Problem.canvas }
            let bounds = Rect(minX:0,minY:0,maxX:Double(frame.width),maxY:Double(frame.height))
            return Viewport(art:VectorArt(shapes:[],bounds:bounds),image:UIImage(cgImage:image),mapping:frame.localToPixel)
        }
        guard let art = layer.vectorArt(at:vm.currentTime), !art.isEmpty else { throw VectorBucket.Problem.overlay }
        return Viewport(art:try art.resolvingInk(at:vm.currentTime,rest:layer.art))
    }

    private func editor(_ original:Viewport) -> some View {
        GeometryReader { geo in
            let shown = compare ? original : (preview ?? original)
            let b = original.art.bounds
            let factor = min(max(1,geo.size.width-30)/max(1,b.width),max(1,geo.size.height-30)/max(1,b.height))
            let x = geo.size.width/2-b.center.x*factor, y = geo.size.height/2-b.center.y*factor
            let to: (Vec2) -> CGPoint = { CGPoint(x:$0.x*factor+x,y:$0.y*factor+y) }
            Canvas { ctx, _ in
                if let image = shown.image {
                    let rect = CGRect(x:x,y:y,width:b.width*factor,height:b.height*factor)
                    ctx.draw(Image(uiImage:image),in:rect)
                }
                for shape in shown.art.shapes {
                    let path = Path { dest in
                        for c in shape.commands {
                            switch c {
                            case .move(let a): dest.move(to:to(a))
                            case .line(let a): dest.addLine(to:to(a))
                            case .quad(let c,let a): dest.addQuadCurve(to:to(a),control:to(c))
                            case .cubic(let c1,let c2,let a): dest.addCurve(to:to(a),control1:to(c1),control2:to(c2))
                            case .close: dest.closeSubpath()
                            }
                        }
                    }
                    if VectorBucket.hasFill(shape) {
                        let swatch = shape.gradient?.fromHex ?? shape.fillHex
                        ctx.fill(path,with:.color(Color(hexString:swatch).opacity(shape.opacity)))
                    }
                    if let hex = shape.strokeHex, VectorBucket.hasStroke(shape) {
                        ctx.stroke(path,with:.color(Color(hexString:hex).opacity(shape.opacity)),
                                   style:StrokeStyle(lineWidth:max(0.6,shape.strokeWidth*factor),lineCap:.round,lineJoin:.round))
                    }
                }
                if let seed {
                    let center = to(original.mapping.apply(seed))
                    let marker = Path(ellipseIn:CGRect(x:center.x-4,y:center.y-4,width:8,height:8))
                    ctx.stroke(marker,with:.color(.black),lineWidth:3)
                    ctx.stroke(marker,with:.color(.white),lineWidth:1.5)
                }
            }
            .background(Theme.card,in:RoundedRectangle(cornerRadius:10))
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { value in
                clear()
                let q = Vec2((value.location.x-x)/factor,(value.location.y-y)/factor)
                seed = original.mapping.inverted.apply(q)
            })
        }.frame(height:245)
            .accessibilityLabel(cutting ? "点按选择需要修整的线" : "点按选择填色起点")
            .accessibilityIdentifier("bucket.canvas")
    }

    private func prepare() {
        guard let seed else { return }
        clear()
        do {
            var copy = vm.project
            if cutting {
                let n = try VectorTrim.apply(layerID:layerID,seed:seed,tolerance:tolerance,mode:trim,in:&copy)
                message = "\(trim.title)：将修改 \(n) 个源形状。"
            } else {
                let n = try VectorBucket.apply(layerID:layerID,seed:seed,gap:mode.takesGap ? gap : 0,
                                               color:mode == .bake ? "" : color,mode:mode,time:vm.currentTime,in:&copy)
                if mode == .seam, let art = source?.art {
                    let seam = try art.bucketSeam(Array(art.shapes.indices))
                    message = String(format:"预演完成：首尾间距 %.3f 局部像素，色块跟随原线。不增加锚点或焊点。",seam.gap)
                } else {
                    message = [.linked,.ring].contains(mode) ? "预演完成：色块跟随原线，不增加可编辑节点。" : mode.isRecolor ? "将替换 \(n) 个实色填充。" : "预演完成：\(n) 个矢量路径命令。"
                }
            }
            preview = try viewport(copy)
            proposed = copy; revision = vm.revision; epoch = vm.documentEpoch; time = vm.currentTime
        } catch { message = error.localizedDescription }
    }

    private func apply() {
        guard let proposed, revision == vm.revision, epoch == vm.documentEpoch, time == vm.currentTime else {
            clear(); message = "起点、时间或工程已更改，请重新预演。"; return
        }
        vm.commitBucketPreview(proposed,label:cutting ? trim.title : mode.title)
        dismiss()
    }
}
