import AVFoundation
import UIKit

/// ぴこり風インスタントカメラのセッション(単一カメラ・前後反転・フラッシュ・カメラコントロール)。
final class InstantCameraSession: NSObject, AVCapturePhotoCaptureDelegate, AVCaptureSessionControlsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    let preview = AVCaptureVideoPreviewLayer()
    private let output = AVCapturePhotoOutput()
    private var input: AVCaptureDeviceInput?
    private var device: AVCaptureDevice?
    private var position: AVCaptureDevice.Position = .back
    var flashMode: AVCaptureDevice.FlashMode = .off
    private let queue = DispatchQueue(label: "tochikan.instantcam")
    private var completion: ((UIImage?) -> Void)?
    private var controlsAdded = false

    static var isAvailable: Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
    }

    func configure() {
        queue.async { [self] in
            session.beginConfiguration()
            session.sessionPreset = .photo
            setInput(.back)
            if session.canAddOutput(output) { session.addOutput(output) }
            addCameraControls()
            session.commitConfiguration()
            preview.session = session
            preview.videoGravity = .resizeAspectFill
        }
    }

    /// カメラコントロール(iPhone 16)にズームスライダーを登録。軽押し→スワイプでズーム。
    private func addCameraControls() {
        guard !controlsAdded, session.supportsControls, let device else { return }
        session.setControlsDelegate(self, queue: queue)
        let zoom = AVCaptureSystemZoomSlider(device: device)
        if session.canAddControl(zoom) { session.addControl(zoom) }
        controlsAdded = true
    }

    // AVCaptureSessionControlsDelegate(挙動はデフォルトで良いので空)
    func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}
    func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {}

    private func setInput(_ pos: AVCaptureDevice.Position) {
        if let input { session.removeInput(input) }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: pos),
              let inp = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(inp) else { return }
        session.addInput(inp)
        input = inp
        self.device = device
        position = pos
        if let c = preview.connection, c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = (pos == .front)
        }
    }

    func flip() {
        queue.async { [self] in
            session.beginConfiguration()
            setInput(position == .back ? .front : .back)
            session.commitConfiguration()
        }
    }

    func start() { queue.async { [self] in if !session.isRunning { session.startRunning() } } }
    func stop()  { queue.async { [self] in if session.isRunning { session.stopRunning() } } }

    func capture(completion: @escaping (UIImage?) -> Void) {
        queue.async { [self] in
            self.completion = completion
            let settings = AVCapturePhotoSettings()
            if output.supportedFlashModes.contains(flashMode) { settings.flashMode = flashMode }
            output.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        let image = photo.fileDataRepresentation().flatMap { UIImage(data: $0) }
        let c = completion
        completion = nil
        DispatchQueue.main.async { c?(image) }
    }
}
