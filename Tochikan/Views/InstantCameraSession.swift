import AVFoundation
import UIKit

/// ぴこり風インスタントカメラのセッション(単一カメラ・前後反転・フラッシュ)。
final class InstantCameraSession: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    let preview = AVCaptureVideoPreviewLayer()
    private let output = AVCapturePhotoOutput()
    private var input: AVCaptureDeviceInput?
    private var position: AVCaptureDevice.Position = .back
    var flashMode: AVCaptureDevice.FlashMode = .off
    private let queue = DispatchQueue(label: "tochikan.instantcam")
    private var completion: ((UIImage?) -> Void)?

    static var isAvailable: Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
    }

    func configure() {
        queue.async { [self] in
            session.beginConfiguration()
            session.sessionPreset = .photo
            setInput(.back)
            if session.canAddOutput(output) { session.addOutput(output) }
            session.commitConfiguration()
            preview.session = session
            preview.videoGravity = .resizeAspectFill
        }
    }

    private func setInput(_ pos: AVCaptureDevice.Position) {
        if let input { session.removeInput(input) }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: pos),
              let inp = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(inp) else { return }
        session.addInput(inp)
        input = inp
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
