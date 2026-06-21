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

        // ① ズームスライダー
        let zoom = AVCaptureSystemZoomSlider(device: device)
        if session.canAddControl(zoom) { session.addControl(zoom) }

        // ② 内カメ / 0.5× / 1× / 2× の切替ピッカー
        let picker = AVCaptureIndexPicker("カメラ", symbolName: "camera.aperture",
                                          localizedIndexTitles: ["👤", "0.5×", "1×", "2×"])
        picker.selectedIndex = CamPreset.wide1x.rawValue
        picker.setActionQueue(queue) { [weak self] index in
            if let preset = CamPreset(rawValue: index) { self?.applyPresetSync(preset) }
        }
        if session.canAddControl(picker) { session.addControl(picker) }

        controlsAdded = true
    }

    // AVCaptureSessionControlsDelegate(挙動はデフォルトで良いので空)
    func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}
    func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {}

    private func setInput(_ pos: AVCaptureDevice.Position) {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: pos) else { return }
        setInput(device: device, mirrored: pos == .front, pos: pos)
    }

    private func setInput(device newDevice: AVCaptureDevice, mirrored: Bool, pos: AVCaptureDevice.Position) {
        if let input { session.removeInput(input) }
        guard let inp = try? AVCaptureDeviceInput(device: newDevice), session.canAddInput(inp) else { return }
        session.addInput(inp)
        input = inp
        self.device = newDevice
        position = pos
        if let c = preview.connection, c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = mirrored
        }
    }

    private func setZoomSync(_ factor: CGFloat) {
        guard let device, (try? device.lockForConfiguration()) != nil else { return }
        device.videoZoomFactor = max(device.minAvailableVideoZoomFactor,
                                     min(factor, device.maxAvailableVideoZoomFactor))
        device.unlockForConfiguration()
    }

    /// カメラコントロールのプリセット(内カメ / 0.5× / 1× / 2×)。
    enum CamPreset: Int, CaseIterable { case front = 0, ultraWide, wide1x, wide2x }

    /// 画面のセレクタからプリセットを適用(キューに載せて実行)。
    func applyPreset(_ p: CamPreset) {
        queue.async { [self] in applyPresetSync(p) }
    }

    private func applyPresetSync(_ p: CamPreset) {
        session.beginConfiguration()
        switch p {
        case .front:
            if let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) {
                setInput(device: d, mirrored: true, pos: .front)
            }
        case .ultraWide:
            if let d = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back) {
                setInput(device: d, mirrored: false, pos: .back); setZoomSync(1)
            } else if let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) {
                setInput(device: d, mirrored: false, pos: .back); setZoomSync(1)
            }
        case .wide1x:
            if let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) {
                setInput(device: d, mirrored: false, pos: .back); setZoomSync(1)
            }
        case .wide2x:
            if let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) {
                setInput(device: d, mirrored: false, pos: .back); setZoomSync(2)
            }
        }
        session.commitConfiguration()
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
