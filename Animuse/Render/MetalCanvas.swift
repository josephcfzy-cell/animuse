import SwiftUI
import MetalKit

struct MetalCanvas: UIViewRepresentable {
    let renderer: Renderer?
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: renderer?.device)
        if let renderer { renderer.configure(view: view) }
        view.delegate = renderer
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        // Both editor and chat can own a canvas. Model updates include scrubs, camera
        // gestures, playback, onion-skin changes and edits; async assets redraw separately.
        uiView.isOpaque = !model.project.transparentBackground
        if scenePhase == .active { uiView.setNeedsDisplay() }
    }
}
