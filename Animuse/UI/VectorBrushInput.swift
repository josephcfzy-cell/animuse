import SwiftUI
import UIKit

/// SwiftUI's DragGesture doesn't expose Pencil force. Both brush modes use
/// the same touch stream. Selection, IK and point editing keep their gestures.
struct VectorBrushInput: UIViewRepresentable {
    let model: AppModel

    func makeUIView(context: Context) -> Surface {
        let surface = Surface()
        surface.backgroundColor = .clear
        surface.isMultipleTouchEnabled = true
        surface.isAccessibilityElement = false
        surface.model = model
        return surface
    }

    func updateUIView(_ uiView: Surface, context: Context) { uiView.model = model }

    static func dismantleUIView(_ uiView: Surface, coordinator: ()) {
        uiView.cancel()
        uiView.model = nil
    }

    final class Surface: UIView {
        weak var model: AppModel?
        private weak var active: UITouch?
        private var previousPressure = 1.0
        private var start: (document:UUID, revision:Int, time:Double, advanced:Bool)?

        private func stillDrawing(_ model:AppModel) -> Bool {
            guard let start else { return false }
            return model.inputActive && model.tool == .draw && !model.project.isPerspectiveCamera
                && start.document == model.documentEpoch && start.revision == model.revision
                && start.time == model.currentTime && start.advanced == model.useVectorBrush
        }

        private func pressure(_ touch: UITouch) -> Double {
            guard touch.type == .pencil, touch.maximumPossibleForce > 0 else { return 1 }
            if touch.force <= 0 { return previousPressure }
            previousPressure = min(1,max(0.051,Double(touch.force/touch.maximumPossibleForce)))
            return previousPressure
        }

        private func point(_ t: UITouch) -> Vec2 {
            let p = t.preciseLocation(in:self)
            return Vec2(p.x,p.y)
        }

        func cancel() {
            if active != nil { model?.cancelVectorStroke() }
            active = nil; start = nil
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let model, model.tool == .draw, !model.project.isPerspectiveCamera,
                  active == nil, touches.count == 1, let t = touches.first,
                  (event?.touches(for:self)?.count ?? 1) == 1
            else { cancel(); return }
            active = t
            previousPressure = t.type == .pencil ? 0.25 : 1
            model.toolBegan(at:point(t),size:bounds.size,force:pressure(t))
            if t.type != .pencil || t.maximumPossibleForce <= 0 {
                model.vectorTouch = model.vectorTouch?.withoutForceSensor()
            }
            start = (model.documentEpoch,model.revision,model.currentTime,model.useVectorBrush)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let model, let t = active, touches.contains(t), stillDrawing(model) else { cancel(); return }
            for sample in event?.coalescedTouches(for:t) ?? [t] {
                model.toolChanged(at:point(sample),size:bounds.size,force:pressure(sample))
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let model, let t = active, touches.contains(t), stillDrawing(model) else { cancel(); return }
            model.toolChanged(at:point(t),size:bounds.size,force:pressure(t))
            model.toolEnded()
            active = nil; start = nil
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event:UIEvent?) { cancel() }
    }
}

enum VectorBrushPreview {
    static func draw(_ art: VectorArt, erasing:Bool, in context:inout GraphicsContext) {
        for shape in art.shapes {
            let path = Path(VectorRasterizer.cgPath(for:shape))
            let paint = Color(hexString:shape.fillHex)
            context.fill(path, with:.color(paint.opacity(erasing ? 0.3 : shape.opacity)))
            if !erasing, let pen = shape.strokeHex, shape.strokeWidth > 0 {
                context.stroke(path, with:.color(Color(hexString:pen).opacity(shape.opacity)), style:StrokeStyle(lineWidth:CGFloat(shape.strokeWidth),lineCap:.round,lineJoin:.round))
            }
            if erasing {
                context.stroke(path, with:.color(paint.opacity(0.8)), lineWidth:1)
            }
        }
    }
}
