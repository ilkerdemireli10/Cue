import AVFoundation
import SwiftUI
import UIKit

/// Live camera preview that stays upright as the device rotates. Front camera is shown mirrored,
/// like a mirror; the saved video is not mirrored.
struct CameraPreviewUI: UIViewRepresentable {
    let session: AVCaptureSession
    let device: AVCaptureDevice?

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = session
        v.attach(device)
        return v
    }

    func updateUIView(_ v: PreviewView, context: Context) {
        if v.previewLayer.session !== session { v.previewLayer.session = session }
        v.attach(device)
    }

    /// Detach before the layer is released (releasing an attached layer while the session stops deadlocks).
    static func dismantleUIView(_ v: PreviewView, coordinator: ()) {
        v.detach()
        v.previewLayer.session = nil
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        private var coordinator: AVCaptureDevice.RotationCoordinator?
        private var observation: NSKeyValueObservation?
        private var deviceID: String?

        override init(frame: CGRect) {
            super.init(frame: frame)
            previewLayer.videoGravity = .resizeAspectFill
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { fatalError() }

        func attach(_ device: AVCaptureDevice?) {
            guard let device, device.uniqueID != deviceID else { return }
            deviceID = device.uniqueID
            let c = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
            coordinator = c
            apply(c.videoRotationAngleForHorizonLevelPreview)
            observation = c.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] c, _ in
                let angle = c.videoRotationAngleForHorizonLevelPreview
                DispatchQueue.main.async { self?.apply(angle) }
            }
        }

        func detach() {
            observation = nil
            coordinator = nil
            deviceID = nil
        }

        private func apply(_ angle: CGFloat) {
            guard let conn = previewLayer.connection, conn.isVideoRotationAngleSupported(angle) else { return }
            conn.videoRotationAngle = angle
        }
    }
}
