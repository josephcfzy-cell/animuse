import SwiftUI

struct PointGroupSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID: UUID

    @State private var shape = 0
    @State private var chosen = Set<Int>()
    @State private var useAll = true
    @State private var keyed = true
    @State private var kind: Kind = .affine
    @State private var sx = "1"
    @State private var sy = "1"
    @State private var sxShear = "0"
    @State private var syShear = "0"
    @State private var rotation = "0"
    @State private var dx = "0"
    @State private var dy = "0"
    @State private var corners = Array(repeating: "", count: 8)
    @State private var cx = "0"
    @State private var cy = "0"
    @State private var radius = "80"
    @State private var strength = "1"
    @State private var bendAngle = "45"
    @State private var noiseRadius = "5"
    @State private var noiseSeed = "17"
    @State private var message = ""
    @State private var preview: VectorArt?
    @State private var before: Project?
    @State private var epoch: UUID?
    @State private var revision = 0
    @State private var previewOp: PointGroupEdit.Operation?
    @State private var previewTime = 0.0
    @State private var pivotX = ""
    @State private var pivotY = ""
    @State private var customPivot = false
    @State private var mode: DragMode = .marquee
    @State private var touch: Touch?
    @State private var touchPreview = false

    private enum DragMode:String,CaseIterable {
        case marquee = "框选", move = "平移", scale = "缩放", rotate = "旋转", shear = "斜切", pivot = "支点"
    }
    private struct Touch {
        var start:Vec2
        var end:Vec2
        var corner:Int?
    }

    enum Kind: String, CaseIterable {
        case affine = "缩放／旋转／斜切"
        case perspective = "透视四角"
        case horizontal = "横向弯曲", vertical = "纵向弯曲", noise = "节点扰动"
        case recover = "局部恢复笔"
    }

    @ViewBuilder private func pointSelection(_ layer: Layer, _ art: VectorArt) -> some View {
        Section {
            if art.shapes.count > 1 {
                Picker("形状", selection: $shape) {
                    Text("多形状统一变换").tag(-1)
                    Text("跨形状选择锚点").tag(-2)
                    ForEach(art.shapes.indices, id: \.self) { i in Text("形状 \(i)").tag(i) }
                }
                .onChange(of: shape) { _, next in
                    chosen = []; useAll = true
                    if next < 0 { kind = .affine; mode = .move }
                    resetPreview(); seedCorners(art)
                }
            }
            Toggle(shape == -1 ? "全部形状" : "全部锚点", isOn: $useAll)
                .onChange(of: useAll) { _, _ in resetPreview(); seedCorners(art) }
            if kind == .affine {
                Picker("拖动",selection:$mode) {
                    ForEach(DragMode.allCases,id:\.self) { t in Text(t.rawValue).tag(t) }
                }.pickerStyle(.segmented)
            }
            plane(art, compare: preview)
            if kind == .perspective {
                Text("拖动编号角点调整目标四边形，空白处拖框重选锚点。").font(.caption)
            } else if kind == .affine {
                Text("在图中拖动。缩放和斜切以支点为轴；旋转沿支点画弧。").font(.caption)
            }
            if !useAll {
                Text(chosen.isEmpty ? "点按图中节点选择" : "已选 \(chosen.count) 个" + (shape == -1 ? "形状" : "锚点"))
                NavigationLink("按编号选择") { picker(art) }
                Button("反选") {
                    let all = shape == -1 ? Array(art.shapes.indices) : PointGroupEdit.anchorList(art,shape:shape).map { selectionCode($0.ref) }
                    chosen = Set(all).subtracting(chosen)
                    resetPreview(); seedCorners(art)
                }
            }
            Toggle("写入当前形状帧", isOn: $keyed)
                .disabled(kind == .recover || layer.hasPointKeys)
                .onChange(of: keyed) { _, _ in resetPreview() }
        } footer: {
            Text("局部坐标。使用从 0 起的形状和命令号。框选含隐藏锚点；边界段只移动所选锚点及其控制柄，同结点联动。")
        }
    }

    @ViewBuilder private func pointTransform(_ art: VectorArt) -> some View {
        Section {
            Picker("方式", selection: $kind) {
                ForEach(shape < 0 ? [.affine,.perspective] : Kind.allCases, id: \.self) { t in Text(t.rawValue).tag(t) }
            }
            .onChange(of: kind) { _, mode in
                if mode == .recover { keyed = true }
                resetPreview()
                seedCorners(art)
            }
            switch kind {
            case .affine:
                Toggle("指定变换支点",isOn:$customPivot).onChange(of:customPivot) { _, on in resetPreview(); if !on { seedCorners(art) } }
                if customPivot { field("支点 X",$pivotX); field("支点 Y",$pivotY) }
                field("X 缩放", $sx); field("Y 缩放", $sy)
                field("旋转角度", $rotation); field("X 斜切", $sxShear); field("Y 斜切", $syShear)
                field("X 位移", $dx); field("Y 位移", $dy)
            case .perspective:
                ForEach(0..<4, id: \.self) { i in
                    HStack {
                        Text(["左上","右上","右下","左下"][i])
                        TextField("X", text: $corners[i*2]).keyboardType(.numbersAndPunctuation).monospacedDigit()
                        TextField("Y", text: $corners[i*2+1]).keyboardType(.numbersAndPunctuation).monospacedDigit()
                    }
                }
                Button("取当前点群外框") { seedCorners(art) }
            case .horizontal, .vertical:
                field("弧角（度）", $bendAngle)
                Text("拖动画面调整角度，反向拖动可反弯。只移动已选节点和控制柄，长直线可先细分。").font(.footnote)
            case .noise:
                field("最大偏移（像素）", $noiseRadius)
                field("随机种子", $noiseSeed)
                Button("更换种子") { noiseSeed = String(Int.random(in:0...2147483647)) }
            case .recover:
                field("笔触中心 X", $cx); field("笔触中心 Y", $cy)
                field("半径", $radius); field("强度 0–1", $strength)
                Text("只把半径内节点按距离拉回基准画稿；与笔触中心越远，变化越小。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } footer: {
            if kind == .perspective {
                Text("选定形状共享同一透视四边形。整段入选的曲线按局部误差 ≤0.02 像素自适应细分；旧形状帧同步精确分割，节点编号可能改变。")
            } else if kind == .noise {
                Text("相同种子和节点编号可复现偏移。相连手柄跟随各自的锚点。")
            } else if kind == .affine {
                Text("默认支点为选中锚点的外框中心。按缩放、斜切、旋转、平移的顺序应用。")
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let layer = vm.project.layer(layerID), let art = layer.vectorArt(at: vm.currentTime) {
                    pointSelection(layer, art)
                    pointTransform(art)
                    Section {
                        Button("查看变形预览") { prepare() }
                            .disabled(!useAll && chosen.isEmpty)
                            .accessibilityIdentifier("pointgroup.preview")
                        if preview != nil {
                            Button("应用到工程") { apply() }
                                .accessibilityIdentifier("pointgroup.apply")
                        }
                        if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
                    }
                } else { Text("该矢量层已移除。") }
            }
            .navigationTitle("点群变形")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
        // A form row can appear late or be recycled while scrolling; seed
        // once on sheet presentation, not on the review button's appearance.
        .onAppear {
            if corners.allSatisfy({ $0.isEmpty }),
               let art = vm.project.layer(layerID)?.vectorArt(at:vm.currentTime) {
                seedCorners(art)
            }
        }
        .onChange(of: [sx, sy, sxShear, syShear, rotation, dx, dy, cx, cy, radius, strength, pivotX, pivotY, bendAngle, noiseRadius, noiseSeed] + corners) { _, _ in
            resetPreview()
            if touchPreview { touchPreview = false; prepare() }
        }
        .onChange(of: vm.revision) { _, _ in resetPreview() }
        .onChange(of: vm.currentTime) { _, _ in resetPreview() }
    }

    private func picker(_ art: VectorArt) -> some View {
        List {
            if shape == -1 {
                ForEach(art.shapes.indices,id:\.self) { i in
                    Button { toggle(i); seedCorners(art) } label: {
                        HStack { Text("形状 \(i)"); Spacer(); if chosen.contains(i) { Image(systemName:"checkmark") } }
                    }
                }
            } else {
            ForEach(PointGroupEdit.anchorList(art, shape: shape), id: \.ref) { pt in
                let id = selectionCode(pt.ref)
                Button {
                    toggle(id); seedCorners(art)
                } label: {
                    HStack {
                        Text((shape == -2 ? "形状 \(pt.ref.shape) · " : "") + "节点 \(pt.ref.command)  ·  \(number(pt.position.x)), \(number(pt.position.y))").monospacedDigit()
                        Spacer()
                        if chosen.contains(id) { Image(systemName: "checkmark") }
                    }
                }
            }
            }
        }.navigationTitle(shape == -1 ? "选择形状" : "选择锚点")
    }

    private func selectionCode(_ ref:PointRef) -> Int {
        if shape == -2 { return PointGroupEdit.anchorCode(ref) }
        return shape == -1 ? ref.shape : ref.command
    }

    private func toggle(_ id: Int) {
        if !chosen.insert(id).inserted { chosen.remove(id) }
        resetPreview()
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(title, text: text)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numbersAndPunctuation)
                .monospacedDigit()
        }
    }

    private func plane(_ art: VectorArt, compare: VectorArt?) -> some View {
        let anchors = PointGroupEdit.anchorList(art, shape: shape)
        let a = shape < 0 ? art.shapes.flatMap(\.commands) : art.shapes.indices.contains(shape) ? art.shapes[shape].commands : []
        let b = shape < 0 ? (compare?.shapes.flatMap(\.commands) ?? []) : compare?.shapes.indices.contains(shape) == true ? compare?.shapes[shape].commands ?? [] : []
        let selectedBounds = shape < 0 ? art.bounds : VectorArt.computeBounds(art.shapes.indices.contains(shape) ? [art.shapes[shape]] : [])
        let outputBounds = compare.map { art in
            shape < 0 ? art.bounds : VectorArt.computeBounds(art.shapes.indices.contains(shape) ? [art.shapes[shape]] : [])
        }
        let quad = kind == .perspective ? cornerValues : []
        let low = quad + [Vec2(selectedBounds.minX,selectedBounds.minY)]
        let high = quad + [Vec2(selectedBounds.maxX,selectedBounds.maxY)]
        let minX = min(low.map(\.x).min() ?? selectedBounds.minX, outputBounds?.minX ?? selectedBounds.minX)
        let maxX = max(high.map(\.x).max() ?? selectedBounds.maxX, outputBounds?.maxX ?? selectedBounds.maxX)
        let minY = min(low.map(\.y).min() ?? selectedBounds.minY, outputBounds?.minY ?? selectedBounds.minY)
        let maxY = max(high.map(\.y).max() ?? selectedBounds.maxY, outputBounds?.maxY ?? selectedBounds.maxY)

        return GeometryReader { geometry in
            let k = min(max(1,geometry.size.width-56)/max(1,maxX-minX),
                        max(1,geometry.size.height-56)/max(1,maxY-minY))
            let fx = geometry.size.width/2 - CGFloat((minX+maxX)/2) * k
            let fy = geometry.size.height/2 - CGFloat((minY+maxY)/2) * k
            let p: (Vec2) -> CGPoint = { v in CGPoint(x: v.x*k+fx,y: v.y*k+fy) }
            let local: (CGPoint) -> Vec2 = { q in Vec2((q.x-fx)/k,(q.y-fy)/k) }
            Canvas { context, _ in
                func outline(_ commands: [PathCommand]) -> Path {
                    Path { path in
                        for c in commands {
                            switch c {
                            case .move(let v): path.move(to: p(v))
                            case .line(let v): path.addLine(to: p(v))
                            case .quad(let control, let to): path.addQuadCurve(to: p(to), control: p(control))
                            case .cubic(let c1, let c2, let to): path.addCurve(to: p(to), control1: p(c1), control2: p(c2))
                            case .close: path.closeSubpath()
                            }
                        }
                    }
                }
                context.stroke(outline(a), with: .color(Theme.blue.opacity(b.isEmpty ? 0.85 : 0.4)), lineWidth: 1.5)
                if !b.isEmpty { context.stroke(outline(b), with: .color(Theme.green), lineWidth: 2) }
                for pt in anchors {
                    let point = p(pt.position)
                    let box = CGRect(x:point.x-3.5,y:point.y-3.5,width:7,height:7)
                    let active = useAll || chosen.contains(selectionCode(pt.ref))
                    context.fill(Path(ellipseIn: box), with: .color(active ? Theme.accent : Theme.blue))
                }
                overlay(&context,quad:quad,screen:p)
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:4,coordinateSpace:.local)
                .onChanged { event in
                    if touch == nil {
                        let hit = quad.indices.min { distance(p(quad[$0]),event.startLocation) < distance(p(quad[$1]),event.startLocation) }
                        let corner = hit.flatMap { distance(p(quad[$0]),event.startLocation) < 24 ? $0 : nil }
                        touch = Touch(start:local(event.startLocation),end:local(event.location),corner:corner)
                    } else { touch?.end = local(event.location) }
                }
                .onEnded { event in
                    guard var drag = touch else { return }
                    touch = nil; drag.end = local(event.location)
                    finish(drag,art:art)
                })
            .simultaneousGesture(SpatialTapGesture().onEnded { response in
                guard touch == nil else { return }
                let v = local(response.location)
                if kind == .recover { cx = number(v.x); cy = number(v.y); return }
                if kind == .affine && mode == .pivot {
                    customPivot = true; pivotX = number(v.x); pivotY = number(v.y); return
                }
                let nearest = anchors.min { a,b in distance(response.location,p(a.position)) < distance(response.location,p(b.position)) }
                if !useAll, let nearest, distance(response.location,p(nearest.position)) < 16 {
                    toggle(selectionCode(nearest.ref)); seedCorners(art)
                }
            })
        }
        .frame(height: 260)
        .accessibilityIdentifier("pointgroup.canvas")
        .accessibilityLabel("节点编辑画布，可通过按编号选择锚点或输入坐标")
    }

    private var cornerValues:[Vec2] {
        guard let v = try? corners.map(value), v.count == 8 else { return [] }
        let result = (0..<4).map { Vec2(v[2*$0],v[2*$0+1]) }
        return result.allSatisfy(VectorPointAnimation.valid) ? result : []
    }
    private func overlay(_ context:inout GraphicsContext,quad:[Vec2],screen:(Vec2)->CGPoint) {
        if kind == .affine, let x = try? value(pivotX), let y = try? value(pivotY), VectorPointAnimation.valid(Vec2(x,y)) {
            let c = screen(Vec2(x,y))
            let circle = Path(ellipseIn:CGRect(x:c.x-6,y:c.y-6,width:12,height:12))
            context.stroke(circle,with:.color(.orange),lineWidth:2)
        }
        if quad.count == 4 {
            var points = quad
            if let touch, let i = touch.corner { points[i] += touch.end-touch.start }
            var line = Path(); line.move(to:screen(points[0]))
            for q in points.dropFirst() { line.addLine(to:screen(q)) }
            line.closeSubpath()
            context.stroke(line,with:.color(.orange),style:StrokeStyle(lineWidth:1.5,dash:[4,3]))
            for (i,q) in points.enumerated() {
                let v = screen(q)
                context.fill(Path(ellipseIn:CGRect(x:v.x-10,y:v.y-10,width:20,height:20)),with:.color(.orange))
                context.draw(Text(String(i+1)).font(.caption.bold()).foregroundColor(.black),at:v)
            }
        }
        if let touch, touch.corner == nil {
            let u = screen(touch.start), v = screen(touch.end)
            var path = Path()
            if kind == .perspective || (kind == .affine && mode == .marquee) {
                path.addRect(CGRect(x:min(u.x,v.x),y:min(u.y,v.y),width:abs(u.x-v.x),height:abs(u.y-v.y)))
                context.fill(path,with:.color(Theme.blue.opacity(0.12)))
            } else { path.move(to:u); path.addLine(to:v) }
            context.stroke(path,with:.color(Theme.accent),lineWidth:1.5)
        }
    }

    private func finish(_ drag:Touch,art:VectorArt) {
        resetPreview()
        let d = drag.end-drag.start
        do {
            if kind == .horizontal || kind == .vertical {
                bendAngle = number(max(-300,min(300,kind == .horizontal ? -d.y : -d.x)))
            } else if kind == .noise {
                noiseRadius = number(min(4096,d.length))
            } else if kind == .recover {
                cx = number(drag.end.x); cy = number(drag.end.y)
            } else if kind == .perspective, let i = drag.corner, cornerValues.count == 4 {
                let q = cornerValues[i]+d
                corners[i*2] = number(q.x); corners[i*2+1] = number(q.y)
            } else if kind == .perspective || mode == .marquee {
                if shape < 0 {
                    let x = min(drag.start.x,drag.end.x)...max(drag.start.x,drag.end.x)
                    let y = min(drag.start.y,drag.end.y)...max(drag.start.y,drag.end.y)
                    let found = Set(PointGroupEdit.anchorList(art,shape:shape).filter { x.contains($0.position.x) && y.contains($0.position.y) }.map { selectionCode($0.ref) })
                    guard !found.isEmpty else { throw PointGroupEdit.Problem.selection }
                    chosen = found
                } else {
                    chosen = Set(try PointGroupEdit.marquee(art,shape:shape,from:drag.start,to:drag.end))
                }
                useAll = false; seedCorners(art)
                return
            } else {
                let center = Vec2(try value(pivotX),try value(pivotY))
                let a = drag.start-center, b = drag.end-center
                switch mode {
                case .move: dx = number(try value(dx)+d.x); dy = number(try value(dy)+d.y)
                case .pivot:
                    customPivot = true; pivotX = number(drag.end.x); pivotY = number(drag.end.y)
                    return
                case .scale:
                    if abs(a.x)>0.01 { sx = number(try value(sx)*b.x/a.x) }
                    if abs(a.y)>0.01 { sy = number(try value(sy)*b.y/a.y) }
                case .rotate:
                    guard min(a.length,b.length)>0.01 else { throw PointGroupEdit.Problem.parameters }
                    let angle = atan2(a.x*b.y-a.y*b.x,a.dot(b))*180/Double.pi
                    rotation = number(try value(rotation)+angle)
                case .shear:
                    if abs(a.y)>0.01 { sxShear = number(try value(sxShear)+d.x/a.y) }
                    if abs(a.x)>0.01 { syShear = number(try value(syShear)+d.y/a.x) }
                case .marquee: return
                }
            }
            touchPreview = true
        } catch { message = error.localizedDescription }
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x-b.x, a.y-b.y) }
    private func number(_ n: Double) -> String { String(format: "%.9g", locale: Locale(identifier: "en_US_POSIX"), n) }
    private func value(_ s: String) throws -> Double {
        guard let v = Double(s.replacingOccurrences(of: ",", with: ".")), v.isFinite else {
            throw PointGroupEdit.Problem.parameters
        }
        return v
    }
    private func seedCorners(_ art: VectorArt) {
        let list = PointGroupEdit.anchorList(art,shape:shape).filter { useAll || chosen.isEmpty || chosen.contains(selectionCode($0.ref)) }
        guard let l = list.map(\.position.x).min(), let r = list.map(\.position.x).max(),
              let t = list.map(\.position.y).min(), let b = list.map(\.position.y).max() else { return }
        corners = [l,t,r,t,r,b,l,b].map(number)
        cx = number((l+r)/2); cy = number((t+b)/2)
        if !customPivot { pivotX = cx; pivotY = cy }
    }
    private func resetPreview() { preview = nil; previewOp = nil; before = nil; message = "" }

    private func prepare() {
        let ids = useAll ? [] : chosen.sorted()
        guard useAll || !ids.isEmpty else { return }
        do {
            let op: PointGroupEdit.Operation
            switch kind {
            case .affine:
                op = .affine(scale: Vec2(try value(sx),try value(sy)), rotation:try value(rotation),
                             shear:Vec2(try value(sxShear),try value(syShear)), offset:Vec2(try value(dx),try value(dy)),
                             pivot:customPivot ? Vec2(try value(pivotX),try value(pivotY)) : nil)
            case .perspective:
                let raw = try corners.map(value)
                op = .perspective(corners: (0..<4).map { Vec2(raw[$0*2], raw[$0*2+1]) })
            case .horizontal, .vertical:
                op = .arc(vertical:kind == .vertical,degrees:try value(bendAngle))
            case .noise:
                guard let seed = Int(noiseSeed) else { throw PointGroupEdit.Problem.parameters }
                op = .jitter(radius:try value(noiseRadius),seed:seed)
            case .recover:
                op = .restore(center: Vec2(try value(cx),try value(cy)),radius: try value(radius),strength: try value(strength))
            }
            let t = vm.currentTime
            var draft = vm.project
            let count = try PointGroupEdit.apply(layerID: layerID, shape: shape, anchors: ids, operation: op,
                                                 time: t, keyed: keyed, in: &draft)
            guard count > 0 else { resetPreview(); message = "选中区域没有变化。"; return }
            previewOp = op; previewTime = t; before = vm.project; revision = vm.revision; epoch = vm.documentEpoch
            preview = draft.layer(layerID)?.vectorArt(at: t)
            message = "\(count) 个锚点或其控制柄会改变。绿色轮廓为预计结果。"
        } catch { resetPreview(); message = error.localizedDescription }
    }

    private func apply() {
        guard let previewOp, let before, before == vm.project, revision == vm.revision, epoch == vm.documentEpoch, previewTime == vm.currentTime else {
            resetPreview(); message = "工程已更改，请重新预览。"; return
        }
        do {
            try vm.editPointGroup(layerID: layerID, shape: shape, anchors: useAll ? [] : chosen.sorted(),
                                  op: previewOp, time: previewTime, keyed: keyed)
            dismiss()
        } catch { resetPreview(); message = error.localizedDescription }
    }
}
