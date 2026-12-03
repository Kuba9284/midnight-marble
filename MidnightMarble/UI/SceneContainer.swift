import SwiftUI
import UIKit
import SceneKit

/// Hosts the Metal-backed SceneKit view that renders the marble machine.
struct SceneContainer: UIViewRepresentable {
    let engine: MarbleEngine

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = UIColor(red: 0.035, green: 0.031, blue: 0.043, alpha: 1)
        view.isOpaque = true
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.showsStatistics = false
        view.rendersContinuously = false
        view.preferredFramesPerSecond = 60
        engine.attach(view: view)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}

    static func dismantleUIView(_ uiView: SCNView, coordinator: ()) {
        uiView.isPlaying = false
        uiView.scene = nil
    }
}
