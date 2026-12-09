import SwiftUI
import MetalKit

struct MetalCanvas: UIViewRepresentable {
    let renderer: Renderer?

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: renderer?.device)
        if let renderer { renderer.configure(view: view) }
        view.delegate = renderer
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {}
}
