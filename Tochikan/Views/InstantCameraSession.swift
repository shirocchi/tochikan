import AVFoundation
import UIKit

/// ぴこり風インスタントカメラのセッション(単一カメラ・前後反転・フラッシュ・カメラコントロール)。
final class InstantCameraSession: NSObject, AVCapturePhotoCaptureDelegate, AVCaptureSessionControlsDelegate, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    let preview = AVCaptureVideoPreviewLayer()
    private let output = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private var input: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var device: AVCaptureDevice?
    private var position: AVCaptureDevice.Position = .back
    var flashMode: AVCaptureDevice.FlashMode = .off
    var onFilmPresetChange: ((FilmPreset) -> Void)?
    var onAsciiFrameChange: ((String) -> Void)?
    var onDitherPreviewFrameChange: ((UIImage?) -> Void)?
    var allowsFilmControls = true
    private let queue = DispatchQueue(label: "tochikan.instantcam")
    private var completion: ((UIImage?) -> Void)?
    private var controlsAdded = false
    private var movieOutputConfigured = false
    private var videoCompletion: (@MainActor @Sendable (URL?, Double, CGSize) -> Void)?
    private var filmPicker: AVCaptureIndexPicker?
    private var selectedFilmPreset: FilmPreset = .standard
    private var selectedFilmGrainAmount = FilmPreset.defaultGrainAmount
    private var lastAsciiFrameAt: CFAbsoluteTime = 0
    private var lastDitherPreviewFrameAt: CFAbsoluteTime = 0

    static var isAvailable: Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
    }

    func configure() {
        queue.async { [self] in
            session.beginConfiguration()
            session.sessionPreset = .high
            setInput(.back)
            setAudioInputIfAuthorized()
            if session.canAddOutput(output) { session.addOutput(output) }
            if session.canAddOutput(videoOutput) {
                videoOutput.alwaysDiscardsLateVideoFrames = true
                videoOutput.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
                ]
                videoOutput.setSampleBufferDelegate(self, queue: queue)
                session.addOutput(videoOutput)
                syncVideoOutputConnection(mirrored: position == .front)
            }
            if session.canAddOutput(movieOutput) {
                session.addOutput(movieOutput)
                movieOutputConfigured = true
                syncMovieOutputConnection(mirrored: position == .front)
            }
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
                                          localizedIndexTitles: ["前", "0.5×", "1×", "2×"])
        picker.selectedIndex = CamPreset.wide1x.rawValue
        picker.setActionQueue(queue) { [weak self] index in
            if let preset = CamPreset(rawValue: index) { self?.applyPresetSync(preset) }
        }
        if session.canAddControl(picker) { session.addControl(picker) }

        if allowsFilmControls {
            // ③ フィルム調。Camera Control 側の選択を画面UIと撮影処理へ同期する。
            let filmPicker = AVCaptureIndexPicker("フィルム", symbolName: "camera.filters",
                                                  localizedIndexTitles: FilmPreset.cameraControlTitles)
            filmPicker.selectedIndex = selectedFilmPreset.rawValue
            filmPicker.setActionQueue(queue) { [weak self] index in
                guard let self, let preset = FilmPreset(rawValue: index) else { return }
                selectedFilmPreset = preset
                DispatchQueue.main.async { [weak self] in
                    self?.onFilmPresetChange?(preset)
                }
            }
            if session.canAddControl(filmPicker) {
                session.addControl(filmPicker)
                self.filmPicker = filmPicker
            }
        }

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
        syncPhotoOutputConnection(mirrored: mirrored)
        syncVideoOutputConnection(mirrored: mirrored)
    }

    private func setAudioInputIfAuthorized() {
        guard audioInput == nil,
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              let audioDevice = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: audioDevice),
              session.canAddInput(input) else { return }
        session.addInput(input)
        audioInput = input
    }

    private func syncVideoOutputConnection(mirrored: Bool) {
        guard let connection = videoOutput.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = mirrored
        }
        syncMovieOutputConnection(mirrored: mirrored)
    }

    private func syncPhotoOutputConnection(mirrored: Bool) {
        guard let connection = output.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = mirrored
        }
    }

    private func syncMovieOutputConnection(mirrored: Bool) {
        guard let connection = movieOutput.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = mirrored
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

    func setFilmPreset(_ preset: FilmPreset) {
        queue.async { [self] in
            selectedFilmPreset = preset
            filmPicker?.selectedIndex = preset.rawValue
            if !preset.isDithered {
                DispatchQueue.main.async { [weak self] in
                    self?.onDitherPreviewFrameChange?(nil)
                }
            }
        }
    }

    func setFilmGrainAmount(_ amount: Double) {
        queue.async { [self] in
            selectedFilmGrainAmount = min(1, max(0, amount))
            lastDitherPreviewFrameAt = 0
        }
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
            syncPhotoOutputConnection(mirrored: position == .front)
            let settings = AVCapturePhotoSettings()
            if output.supportedFlashModes.contains(flashMode) { settings.flashMode = flashMode }
            output.capturePhoto(with: settings, delegate: self)
        }
    }

    func recordShortVideo(maxDuration: TimeInterval = 3, completion: @escaping @MainActor @Sendable (URL?, Double, CGSize) -> Void) {
        queue.async { [self] in
            guard movieOutputConfigured, !movieOutput.isRecording else {
                DispatchQueue.main.async { completion(nil, 0, .zero) }
                return
            }
            videoCompletion = completion
            movieOutput.maxRecordedDuration = CMTime(seconds: maxDuration, preferredTimescale: 600)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("mov")
            movieOutput.startRecording(to: url, recordingDelegate: self)
        }
    }

    func stopRecording() {
        queue.async { [self] in
            if movieOutput.isRecording {
                movieOutput.stopRecording()
            }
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

    func fileOutput(_ output: AVCaptureFileOutput,
                    didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection],
                    error: Error?) {
        let completion = videoCompletion
        videoCompletion = nil

        guard error == nil else {
            try? FileManager.default.removeItem(at: outputFileURL)
            DispatchQueue.main.async { completion?(nil, 0, .zero) }
            return
        }

        let asset = AVURLAsset(url: outputFileURL)
        let duration = CMTimeGetSeconds(asset.duration)
        let size = Self.videoSize(for: asset)
        DispatchQueue.main.async {
            completion?(outputFileURL, duration.isFinite ? duration : 0, size)
        }
    }

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let preset = selectedFilmPreset
        if preset == .ascii {
            let now = CFAbsoluteTimeGetCurrent()
            guard now - lastAsciiFrameAt > 0.16 else { return }
            lastAsciiFrameAt = now
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
                  let frame = Self.asciiFrame(from: pixelBuffer) else {
                return
            }
            DispatchQueue.main.async { [weak self] in
                self?.onAsciiFrameChange?(frame)
            }
            return
        }

        guard preset.isDithered else { return }
        let grainAmount = selectedFilmGrainAmount
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastDitherPreviewFrameAt > 0.12 else { return }
        lastDitherPreviewFrameAt = now
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let frame = preset.ditherPreviewFrame(from: pixelBuffer, grainAmount: grainAmount) else {
            return
        }
        DispatchQueue.main.async { [weak self] in
            self?.onDitherPreviewFrameChange?(frame)
        }
    }

    private static let asciiPalette = Array(" .,:;irsXA253hMHGS#9B&@")

    private static func videoSize(for asset: AVURLAsset) -> CGSize {
        guard let track = asset.tracks(withMediaType: .video).first else { return .zero }
        let transformed = track.naturalSize.applying(track.preferredTransform)
        return CGSize(width: abs(transformed.width), height: abs(transformed.height))
    }

    private static func asciiFrame(from pixelBuffer: CVPixelBuffer) -> String? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_32BGRA,
              let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return nil
        }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bytes = baseAddress.assumingMemoryBound(to: UInt8.self)
        let columns = 96
        let rows = 62
        var lines: [String] = []
        lines.reserveCapacity(rows)

        for row in 0..<rows {
            let y = min(height - 1, row * height / rows + height / rows / 2)
            var line = ""
            line.reserveCapacity(columns)
            for column in 0..<columns {
                let x = min(width - 1, column * width / columns + width / columns / 2)
                let offset = y * bytesPerRow + x * 4
                let blue = Double(bytes[offset])
                let green = Double(bytes[offset + 1])
                let red = Double(bytes[offset + 2])
                let luminance = (0.2126 * red + 0.7152 * green + 0.0722 * blue) / 255
                let adjusted = min(1, max(0, pow(luminance, 0.82) * 1.08 - 0.03))
                let index = min(asciiPalette.count - 1, max(0, Int(adjusted * Double(asciiPalette.count - 1))))
                line.append(asciiPalette[index])
            }
            lines.append(line)
        }

        return lines.joined(separator: "\n")
    }
}
