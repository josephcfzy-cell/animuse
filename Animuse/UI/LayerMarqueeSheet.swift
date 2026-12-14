import SwiftUI
import UIKit

/// A draft stage, separate from the editor's bone, pen and viewport gestures.
/// Rendering an isolated copy avoids putting a pointer sample into autosave.
struct LayerMarqueeSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var edit: LayerMarquee.Session
    @State private var tool = LayerMarquee.Tool.pick
    @State private var combine = LayerMarquee.Combine.replace
    @State private var rule = LayerMarquee.Rule.crossing
    @State private var image: UIImage?
    @State private var painter = ReviewPainter()
    @State private var request = UUID()
    @State private var painted: UUID?
    @State private var error = ""
    @State private var renderError = false
    @State private var change: LayerMarquee.Adjustment?
    @State private var box: Rect?
    @GestureState private var dragging = false
    private let complete: (LayerMarquee.Pick) -> Void

    init(_ value: LayerMarquee.Session, complete: @escaping (LayerMarquee.Pick) -> Void) {
        _edit = State(initialValue:value)
        self.complete = complete
    }

    private var valid: Bool {
        vm.documentEpoch == edit.epoch && vm.revision == edit.revision && vm.currentTime == edit.playhead
    }

    private var center: Vec2? {
        guard let id = edit.pick.main, let m = edit.stage.transforms[id], let layer = edit.project.layer(id) else { return nil }
        return m.apply(layer.pivot)
    }

    private var hint: String {
        switch tool {
        case .pick: return "拖出矩形，或轻点最上层。依图稿几何选取，图片与文字用图框；忽略遮罩裁切、遮挡与粒子。"
        case .primary: return "点按已选图层更换支点。重叠时可点下方的星标。"
        case .move: return "拖动画布移动选区。使用当前网格吸附主选支点。"
        case .rotate: return "绕星标支点拖动旋转。使用当前角度吸附。"
        case .scale: return "从支点外沿半径拖动，整体等比缩放。"
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing:10) {
                Picker("工具",selection:$tool) {
                    Text("框选").tag(LayerMarquee.Tool.pick)
                    Text("主选").tag(LayerMarquee.Tool.primary)
                    Text("移动").tag(LayerMarquee.Tool.move)
                    Text("旋转").tag(LayerMarquee.Tool.rotate)
                    Text("缩放").tag(LayerMarquee.Tool.scale)
                }.pickerStyle(.segmented).accessibilityIdentifier("marquee.tools")
                if tool == .pick {
                    HStack {
                        Picker("选区",selection:$combine) {
                            Text("替换").tag(LayerMarquee.Combine.replace)
                            Text("加选").tag(LayerMarquee.Combine.add)
                            Text("减选").tag(LayerMarquee.Combine.subtract)
                            Text("反选").tag(LayerMarquee.Combine.toggle)
                        }.pickerStyle(.segmented)
                        Picker("命中条件",selection:$rule) {
                            Text("相交").tag(LayerMarquee.Rule.crossing)
                            Text("全含").tag(LayerMarquee.Rule.inside)
                        }.pickerStyle(.menu)
                    }
                }
                HStack {
                    Text("二维设计画布 · 已选 \(edit.pick.ids.count) 层").font(.subheadline)
                    Spacer()
                    Button("重置变换") {
                        do { try edit.reset(); resetGesture(); error = "" }
                        catch { self.error = error.localizedDescription }
                    }.disabled(edit.project == edit.original || dragging)
                }
                GeometryReader { geo in
                    let w = edit.project.canvasWidth, h = edit.project.canvasHeight
                    let zoom = max(0.00001,min(Double(geo.size.width)/w,Double(geo.size.height)/h))
                    stage(zoom:zoom)
                        .frame(width:zoom*w,height:zoom*h)
                        .position(x:geo.size.width/2,y:geo.size.height/2)
                }
                selectionStrip
                Text(valid ? hint : "工程已更改，请取消并重新打开。")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
                if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(Theme.red) }
                if renderError {
                    Button("画面不可用，重试") { request = UUID() }
                }
            }
            .padding()
            .navigationTitle("画布多选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("应用") {
                        do { try vm.commitMarquee(edit); complete(edit.pick); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }.disabled(!valid || dragging || painted != request || !error.isEmpty)
                    .accessibilityIdentifier("marquee.apply")
                }
            }
        }
        .task(id:request) {
            let revision = request
            renderError = false
            let project: Project
            do {
                if let change { project = try edit.preview(change) }
                else { project = edit.project }
            } catch {
                if !Task.isCancelled && revision == request { self.error = error.localizedDescription }
                return
            }
            let data = await painter.image(LayerMarquee.flat(project),at:edit.stage.time)
            guard !Task.isCancelled, request == revision else { return }
            guard let data, let fresh = UIImage(data:data) else { renderError = true; return }
            image = fresh; painted = revision
        }
        .onChange(of:dragging) { _,active in
            // UIKit can cancel a gesture without delivering onEnded.
            if !active && (change != nil || box != nil) { resetGesture() }
        }
        .onChange(of:tool) { _,_ in error = ""; resetGesture() }
    }

    private var selectionStrip: some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack {
                ForEach(edit.pick.ids,id:\.self) { id in
                    HStack {
                        Button {
                            do { try edit.pick.makePrimary(id); error = "" }
                            catch { self.error = error.localizedDescription }
                        } label: {
                            Label(edit.project.layer(id)?.name ?? "图层",
                                  systemImage:id == edit.pick.main ? "star.fill" : "star")
                        }.accessibilityIdentifier("marquee.primary.\(id.uuidString)")
                        Button {
                            do { try edit.pick.choose([id],.subtract); error = "" }
                            catch { self.error = error.localizedDescription }
                        } label: { Image(systemName:"xmark.circle") }
                            .accessibilityLabel("从选区移除\(edit.project.layer(id)?.name ?? "图层")")
                    }.font(.subheadline).padding(10).animuseGlass(cornerRadius:14)
                }
            }
        }.frame(height:50).disabled(dragging)
    }

    private func stage(zoom: Double) -> some View {
        ZStack {
            Color.black.opacity(0.12)
            if let image { Image(uiImage:image).resizable() }
            else if !renderError { ProgressView() }
            Canvas { context,_ in
                let p = center ?? .zero
                let adjust = change ?? LayerMarquee.Adjustment()
                let m = AffineTransform.translation(p+adjust.delta)
                    * .rotation(radians:adjust.angle * Angle.deg2rad)
                    * .scale(adjust.scale,adjust.scale) * .translation(-p)
                for id in edit.pick.ids {
                    guard let b = edit.stage.bounds[id] else { continue }
                    let selected = id == edit.pick.main
                    var path = Path()
                    let corners = [Vec2(b.minX,b.minY),Vec2(b.maxX,b.minY),Vec2(b.maxX,b.maxY),Vec2(b.minX,b.maxY)]
                    for (i,corner) in corners.enumerated() {
                        let point = m.apply(corner)*zoom
                        let cg = CGPoint(x:point.x,y:point.y)
                        if i == 0 { path.move(to:cg) } else { path.addLine(to:cg) }
                    }
                    path.closeSubpath()
                    context.stroke(path,with:.color(selected ? .orange : Theme.accent),
                                   style:StrokeStyle(lineWidth:selected ? 2.2 : 1.5,dash:selected ? [] : [5,3]))
                }
                if center != nil {
                    let pivot = m.apply(p)*zoom
                    let marker = Path(ellipseIn:CGRect(x:pivot.x-5,y:pivot.y-5,width:10,height:10))
                    context.fill(marker,with:.color(.orange))
                    context.stroke(marker,with:.color(.white),lineWidth:1.5)
                }
                if let b = box {
                    let path = Path(CGRect(x:b.minX*zoom,y:b.minY*zoom,width:b.width*zoom,height:b.height*zoom))
                    context.fill(path,with:.color(Theme.accent.opacity(0.12)))
                    context.stroke(path,with:.color(Theme.accent),lineWidth:1.5)
                }
            }
        }
        .clipped().contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:0)
            .updating($dragging) { _,active,_ in active = true }
            .onChanged { value in gesture(value,zoom:zoom,finished:false) }
            .onEnded { value in gesture(value,zoom:zoom,finished:true) })
        .allowsHitTesting(valid && image != nil)
        .accessibilityIdentifier("marquee.canvas")
    }

    private func resetGesture() {
        change = nil; box = nil; request = UUID()
    }

    private func gesture(_ value: DragGesture.Value, zoom: Double, finished: Bool) {
        guard valid else { resetGesture(); return }
        let a = Vec2(value.startLocation.x,value.startLocation.y) / zoom
        let b = Vec2(value.location.x,value.location.y) / zoom
        let tap = a.distance(to:b)*zoom < 4
        error = ""
        do {
            switch tool {
            case .pick, .primary:
                if !finished { box = Rect.bounding(points:[a,b]); return }
                box = nil
                let single = tap || tool == .primary
                let hits = try edit.stage.hits(from:single ? b : a,to:b,rule:single ? .crossing : rule,firstOnly:single)
                if tool == .primary {
                    guard let id = hits.first else { throw LayerMarquee.Problem.primary }
                    try edit.pick.makePrimary(id)
                } else { try edit.pick.choose(hits,combine) }
            case .move, .rotate, .scale:
                if tap { if finished || change != nil { resetGesture() }; return }
                let delta = try edit.adjustment(tool,from:a,to:b,snap:vm.canvasSnap)
                if finished { try edit.finish(delta); resetGesture() }
                else { change = delta; request = UUID() }
            }
        } catch { resetGesture(); self.error = error.localizedDescription }
    }
}
