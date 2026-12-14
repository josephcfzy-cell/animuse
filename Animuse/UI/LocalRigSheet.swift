import SwiftUI

struct LocalRigSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID: UUID?
    @State private var epoch: UUID?
    @State private var name = ""
    @State private var positions = "60,100\n108,100\n145,77"
    @State private var x = ""
    @State private var y = ""
    @State private var radius = "70"
    @State private var message = ""
    @State private var committing = false
    @State private var freehand = true
    @State private var drawing = false
    @State private var stroke = [Vec2]()

    var body: some View {
        NavigationStack {
            Form {
                TextField(layerID == nil ? "骨链名称" : "针骨名称",text:$name)
                if layerID != nil {
                    Section("原稿坐标") {
                        coordinate("X", $x)
                        coordinate("Y", $y)
                        coordinate("半径", $radius)
                    }
                    Text("PNG 由网格变形，矢量图移动锚点与控制柄。保留原有普通骨骼和手绘权重。创建后用针骨位置轨打键；半径太小、未覆盖网格点时请增大范围。")
                        .font(.footnote)
                } else {
                    Picker("输入方式",selection:$freehand) {
                        Text("连笔").tag(true)
                        Text("坐标").tag(false)
                    }.pickerStyle(.segmented)
                    if freehand {
                        Section("从根到末端画一笔") {
                            sketch.frame(height:180)
                            Button("清除笔迹") { stroke = []; drawing = false }.disabled(stroke.isEmpty)
                        }
                    } else {
                        Section("从根到末端，每行一对 x,y") {
                            TextEditor(text:$positions).frame(minHeight:120).monospacedDigit()
                        }
                    }
                    Text("保留主要拐点，第一点是根。骨骼可继续接 IK 或手工绑定。")
                        .font(.footnote)
                }
                if !message.isEmpty { Text(message).foregroundStyle(.red).font(.footnote) }
                Button(layerID == nil ? (freehand ? "用笔迹创建骨链" : "按点创建骨链") : "创建针骨") { commit() }.disabled(committing)
            }
            .navigationTitle(layerID == nil ? "描点骨链" : "局部针骨")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .onAppear {
                epoch = vm.documentEpoch
                if let layer = vm.project.layer(layerID) {
                    let p = layer.bounds.center
                    x = String(p.x.rounded()); y = String(p.y.rounded())
                    name = "针骨"
                } else { name = "骨链" }
            }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
        }
    }

    private var sketch: some View {
        GeometryReader { geometry in
            let pw = max(1,vm.project.canvasWidth)
            let ph = max(1,vm.project.canvasHeight)
            let sx = Double(geometry.size.width)/pw
            let sy = Double(geometry.size.height)/ph
            let factor = max(0.000001,min(sx,sy))
            let ox = (Double(geometry.size.width)-pw*factor)/2
            let oy = (Double(geometry.size.height)-ph*factor)/2
            Canvas { context,_ in
                let area = CGRect(x:ox,y:oy,width:pw*factor,height:ph*factor)
                context.fill(Path(roundedRect:area,cornerRadius:8),with:.color(Theme.secondary.opacity(0.13)))
                guard let first = stroke.first else { return }
                func at(_ p:Vec2) -> CGPoint { CGPoint(x:ox+p.x*factor,y:oy+p.y*factor) }
                var guide = Path()
                guide.move(to:at(first))
                for p in stroke.dropFirst() { guide.addLine(to:at(p)) }
                context.stroke(guide,with:.color(Theme.accent),style:StrokeStyle(lineWidth:3,lineCap:.round,lineJoin:.round))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance:0)
                    .onChanged { value in
                        if !drawing { stroke.removeAll(); drawing = true }
                        let p = Vec2(max(0,min(pw,(Double(value.location.x)-ox)/factor)),
                                     max(0,min(ph,(Double(value.location.y)-oy)/factor)))
                        if stroke.count < 4096, stroke.last.map({ $0.distance(to:p) >= 1.5 }) ?? true { stroke.append(p) }
                    }
                    .onEnded { _ in drawing = false }
            )
            .accessibilityIdentifier("localRig.sketch")
            .accessibilityLabel("手绘骨链")
        }
    }

    private func coordinate(_ title:String, _ value:Binding<String>) -> some View {
        HStack {
            Text(title)
            TextField(title,text:value).multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation)
        }
    }

    private func commit() {
        guard epoch == vm.documentEpoch else { dismiss(); return }
        committing = true
        defer { committing = false }
        do {
            if let layerID {
                guard let xx = Double(x), let yy = Double(y), let r = Double(radius) else { throw LocalRigTools.Problem.point }
                try vm.editLocalRig(.pin(layer:layerID,name:name,center:Vec2(xx,yy),radius:r))
            } else if freehand {
                let tolerance = max(1,min(96,vm.project.canvasWidth/180))
                let points = try LocalRigTools.points(fromStroke:stroke,tolerance:tolerance)
                try vm.editLocalRig(.chain(name:name,points:points))
            } else {
                let values = try positions.split(whereSeparator:\.isNewline).filter { !$0.trimmingCharacters(in:.whitespaces).isEmpty }.map { line in
                    let fields = line.split(separator:",",omittingEmptySubsequences:false)
                    guard fields.count == 2, let a = Double(fields[0].trimmingCharacters(in:.whitespaces)),
                          let b = Double(fields[1].trimmingCharacters(in:.whitespaces)) else { throw LocalRigTools.Problem.point }
                    return Vec2(a,b)
                }
                try vm.editLocalRig(.chain(name:name,points:values))
            }
            dismiss()
        } catch { message = error.localizedDescription }
    }
}
