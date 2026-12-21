import SwiftUI

enum CurveGestureMode: String, CaseIterable {
    case move = "移动", value = "只改值", time = "只改时", box = "框选"
    func filtered(_ delta: Vec2) -> Vec2 {
        Vec2(self == .value ? 0 : delta.x, self == .time ? 0 : delta.y)
    }
}

/// Gesture previews use exactly the same chart coordinate system as the edit.
/// At most one state mutation is made at the end of the entire drag.
struct CurveStudioCanvas: View {
    let plot: CurvePlot
    let mode: CurveGestureMode
    let time: Double
    let fps: Double
    let snap: Bool
    let active: TimelineChannel?
    let selected: Set<TimelineKey>
    let finish: (Vec2, Vec2, Vec2) -> Void
    @GestureState private var drag: DragGesture.Value?

    private func measure(_ size: CGSize) -> Vec2 {
        Vec2(max(1, Double(size.width) - 18), max(1, Double(size.height) - 18))
    }
    private func unit(_ point: CGPoint, _ scale: Vec2) -> Vec2 {
        Vec2((Double(point.x) - 9) / scale.x, (Double(point.y) - 9) / scale.y)
    }
    private func position(_ point: Vec2, _ scale: Vec2) -> CGPoint {
        CGPoint(x: 9 + point.x * scale.x, y: 9 + point.y * scale.y)
    }
    private func path(_ points: [Vec2], _ scale: Vec2) -> Path {
        var line = Path()
        for (index, point) in points.enumerated() {
            if index == 0 { line.move(to: position(point, scale)) }
            else { line.addLine(to: position(point, scale)) }
        }
        return line
    }
    private func movePreview(_ scale: Vec2) -> (Set<TimelineKey>, Vec2)? {
        guard mode != .box, let drag else { return nil }
        let a = unit(drag.startLocation, scale), b = unit(drag.location, scale)
        guard let dot = plot.nearest(a, size: scale, preferred: active) else { return nil }
        var delta = mode.filtered(b - a)
        let frames = max(1, Double(fps)) * plot.span
        if snap && frames > 0 { delta.x = (delta.x * frames).rounded() / frames }
        return (selected.contains(dot.ref) ? selected : [dot.ref], delta)
    }

    var body: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                let scale = measure(size)
                let preview = movePreview(scale)
                var grid = Path()
                for i in 0...6 {
                    let x = Double(i) / 6
                    grid.move(to: position(Vec2(x, 0), scale))
                    grid.addLine(to: position(Vec2(x, 1), scale))
                }
                let bands = (plot.series.first?.height ?? 1) < 1 ? plot.series.count : 4
                for i in 0...bands {
                    let y = Double(i) / Double(bands)
                    grid.move(to: position(Vec2(0, y), scale))
                    grid.addLine(to: position(Vec2(1, y), scale))
                }
                ctx.stroke(grid, with: .color(Theme.stroke))
                for series in plot.series {
                    let ink = Color(hexString: series.lane.ink)
                    if !series.before.isEmpty {
                        ctx.stroke(path(series.before, scale), with: .color(ink.opacity(0.50)),
                                   style: StrokeStyle(lineWidth: 1.4, dash: [4, 4]))
                    }
                    ctx.stroke(path(series.line, scale), with: .color(ink),
                               lineWidth: series.lane.row == active ? 2.5 : 1.5)
                    if !series.evaluated.isEmpty {
                        ctx.stroke(path(series.evaluated,scale),with:.color(ink.opacity(0.9)),
                                   style:StrokeStyle(lineWidth:2,dash:[2,5]))
                    }
                }
                if plot.window.contains(time), plot.span > 0 {
                    let x = (time - plot.window.lowerBound) / plot.span
                    ctx.stroke(path([Vec2(x,0),Vec2(x,1)], scale), with: .color(Theme.accent), lineWidth: 1.2)
                }
                for series in plot.series {
                    let ink = Color(hexString: series.lane.ink)
                    for dot in series.dots {
                        let p = position(dot.position, scale)
                        let picked = selected.contains(dot.ref)
                        let radius: CGFloat = picked ? 5.2 : 3.1
                        let rect = CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
                        let shape = Path(ellipseIn: rect)
                        ctx.fill(shape, with: .color(ink))
                        ctx.stroke(shape, with: .color(picked ? .white : Theme.background), lineWidth: picked ? 1.8 : 0.8)
                        if let preview, preview.0.contains(dot.ref) {
                            let ghost = position(dot.position + preview.1, scale)
                            let hint = CGRect(x: ghost.x - 5, y: ghost.y - 5, width: 10, height: 10)
                            ctx.stroke(Path(ellipseIn: hint), with: .color(ink), lineWidth: 2)
                        }
                    }
                }
                if mode == .box, let drag {
                    let a = drag.startLocation, b = drag.location
                    let bounds = CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(a.x-b.x), height: abs(a.y-b.y))
                    ctx.fill(Path(bounds), with: .color(Theme.blue.opacity(0.16)))
                    ctx.stroke(Path(bounds), with: .color(Theme.blue))
                }
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 15))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($drag) { event, state, _ in state = event }
                .onEnded { event in
                    let scale = measure(geo.size)
                    finish(unit(event.startLocation, scale), unit(event.location, scale), scale)
                })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("多轨曲线图")
        .accessibilityValue("\(plot.series.count) 条曲线，已选 \(selected.count) 个关键帧")
        .accessibilityHint("也可用下方的选段、轨道菜单和数值输入编辑。")
        .accessibilityIdentifier("curves.chart")
    }
}

/// Normalized segment handles have their own padded Y domain. Unlike a
/// clipped unit square this also exposes overshoot handles at −1 and +2.
struct CurveHandlePad: View {
    let a: Vec2
    let b: Vec2
    let update: (Vec2, Vec2) -> Void
    @GestureState private var drag: DragGesture.Value?

    private func pos(_ v: Vec2, _ size: CGSize) -> CGPoint {
        CGPoint(x: 10 + v.x * max(1, size.width - 20), y: 10 + (2 - v.y) / 3 * max(1, size.height - 20))
    }
    private func moved(_ drag: DragGesture.Value, size: CGSize) -> (Vec2,Vec2) {
        let pt = drag.location, start = drag.startLocation
        let x = (Double(pt.x) - 10) / max(1, Double(size.width) - 20)
        let y = (Double(pt.y) - 10) / max(1, Double(size.height) - 20)
        let p = Vec2(max(0, min(1, x)), max(-1, min(2, 2 - 3 * y)))
        let first = pos(a,size), second = pos(b,size)
        let near = hypot(start.x - first.x,start.y - first.y) <= hypot(start.x - second.x,start.y - second.y)
        return near ? (p,b) : (a,p)
    }

    var body: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                let (c1,c2) = drag.map { moved($0, size: size) } ?? (a,b)
                let end = Vec2(1,1)
                var rails = Path()
                for y in [0.0,1.0] {
                    rails.move(to: pos(Vec2(0,y),size)); rails.addLine(to: pos(Vec2(1,y),size))
                }
                ctx.stroke(rails, with: .color(Theme.secondary.opacity(0.35)), style: StrokeStyle(dash: [3,5]))
                var graph = Path()
                graph.move(to: pos(.zero,size))
                graph.addCurve(to: pos(end,size), control1: pos(c1,size), control2: pos(c2,size))
                ctx.stroke(graph, with: .color(Theme.accent), lineWidth: 2.2)
                for (base,control,ink) in [(Vec2.zero,c1,Theme.blue),(end,c2,Theme.green)] {
                    let q = pos(control,size)
                    var line = Path()
                    line.move(to: pos(base,size)); line.addLine(to: q)
                    ctx.stroke(line, with: .color(ink), lineWidth: 1.4)
                    ctx.fill(Path(ellipseIn: CGRect(x: q.x - 6, y: q.y - 6, width: 12, height: 12)), with: .color(ink))
                }
            }
            .background(Theme.card).clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1)
                .updating($drag) { value,state,_ in state = value }
                .onEnded { gesture in
                    let next = moved(gesture,size: geo.size)
                    update(next.0,next.1)
                })
        }
        .frame(height: 152)
        .accessibilityHidden(true)
    }
}
