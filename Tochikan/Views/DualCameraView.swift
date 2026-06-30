import SwiftUI
import AVFoundation

// BeReal 風:片面を撮影 → もう片面に切替 → 2秒後に撮影 → (背面, 前面) を返す。
// 開始カメラは切替可能。同時ライブ表示はしない。標準の単一 AVCaptureSession で入力を差し替える。

enum CameraSide { case back, front
    var toggled: CameraSide { self == .back ? .front : .back }
}

private final class PhotoCompletionStore: @unchecked Sendable {
    private let lock = NSLock()
    private var completion: ((UIImage?) -> Void)?

    func set(_ completion: @escaping (UIImage?) -> Void) {
        lock.lock()
        self.completion = completion
        lock.unlock()
    }

    func take() -> ((UIImage?) -> Void)? {
        lock.lock()
        defer { lock.unlock() }
        let value = completion
        completion = nil
        return value
    }
}

/// カメラを1台ずつ扱うセッション。背面→前面に入力を差し替える。
final class SequentialCameraSession: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    let preview = AVCaptureVideoPreviewLayer()
    private let output = AVCapturePhotoOutput()
    private var currentInput: AVCaptureDeviceInput?
    private let queue = DispatchQueue(label: "tochikan.cam")
    private let completionStore = PhotoCompletionStore()

    static var isAvailable: Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil &&
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) != nil
    }

    func configure() {
        queue.async { [self] in
            session.beginConfiguration()
            session.sessionPreset = .photo
            setInput(position: .back, mirrored: false)
            if session.canAddOutput(output) { session.addOutput(output) }
            session.commitConfiguration()
            preview.session = session
            preview.videoGravity = .resizeAspectFill
        }
    }

    private func setInput(position: AVCaptureDevice.Position, mirrored: Bool) {
        if let cur = currentInput { session.removeInput(cur) }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)
        currentInput = input
        if let conn = preview.connection, conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = mirrored
        }
    }

    func setCamera(_ side: CameraSide) {
        queue.async { [self] in
            session.beginConfiguration()
            setInput(position: side == .back ? .back : .front, mirrored: side == .front)
            session.commitConfiguration()
        }
    }

    func start() { queue.async { [self] in if !session.isRunning { session.startRunning() } } }
    func stop()  { queue.async { [self] in if session.isRunning { session.stopRunning() } } }

    func capture(completion: @escaping (UIImage?) -> Void) {
        completionStore.set(completion)
        queue.async { [self] in
            output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        let image = photo.fileDataRepresentation().flatMap { UIImage(data: $0) }
        let comp = completionStore.take()
        DispatchQueue.main.async { comp?(image) }
    }
}

/// プレビュー用 UIView。layoutSubviews でプレビューレイヤーのサイズを追従させる。
private final class CameraPreviewUIView: UIView {
    let previewLayer: AVCaptureVideoPreviewLayer
    init(previewLayer: AVCaptureVideoPreviewLayer) {
        self.previewLayer = previewLayer
        super.init(frame: .zero)
        previewLayer.videoGravity = .resizeAspectFill
        layer.addSublayer(previewLayer)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer.frame = bounds
    }
}

private struct CameraPreview: UIViewRepresentable {
    let layer: AVCaptureVideoPreviewLayer
    func makeUIView(context: Context) -> CameraPreviewUIView { CameraPreviewUIView(previewLayer: layer) }
    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {}
}

struct DualCameraView: View {
    var onCapture: (_ back: UIImage, _ front: UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var session = SequentialCameraSession()
    @State private var authorized = false
    @State private var configured = false

    private enum Phase { case framingFirst, framingSecond, capturing }
    @State private var phase: Phase = .framingFirst
    @State private var liveSide: CameraSide = .back     // 今映っている面
    @State private var firstSide: CameraSide = .back    // 最初に撮る面
    @State private var images: [CameraSide: UIImage] = [:]
    @State private var countdown = 2

    static var isAvailable: Bool { SequentialCameraSession.isAvailable }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if authorized {
                CameraPreview(layer: session.preview)
                    .ignoresSafeArea()

                IconCropGuide()

                VStack {
                    Text(liveSide == .back ? "背面" : "前面")
                        .font(.az(15)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.black.opacity(0.4), in: Capsule())
                        .padding(.top, 8)
                    Spacer()
                    controls
                }
                // 開始カメラの切替(最初の構図中のみ)
                if phase == .framingFirst {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Button {
                                liveSide = liveSide.toggled
                                firstSide = liveSide
                                session.setCamera(liveSide)
                            } label: {
                                Image(systemName: "arrow.triangle.2.circlepath.camera")
                                    .font(.az(22)).foregroundStyle(.white)
                                    .padding(12).background(.black.opacity(0.4), in: Circle())
                            }
                            .padding(.trailing, 24).padding(.bottom, 40)
                        }
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "camera.fill").font(.az(34))
                    Text("カメラの使用を許可してください")
                    Text("設定 > Tochikan からも変更できます")
                        .font(.az(12)).foregroundStyle(.secondary)
                }
                .foregroundStyle(.white)
            }
        }
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.az(22)).foregroundStyle(.white)
                    .padding(10)
                    .background(.black.opacity(0.4), in: Circle())
                    .padding(.leading, 16)
            }
        }
        .task {
            authorized = await requestCameraPermission()
            if authorized, !configured {
                session.configure(); session.start(); configured = true
            }
        }
        .onDisappear { session.stop() }
    }

    @ViewBuilder
    private var controls: some View {
        switch phase {
        case .framingFirst:
            Button { captureSequence() } label: {
                Circle().fill(.white).frame(width: 72, height: 72)
                    .overlay(Circle().stroke(.white.opacity(0.6), lineWidth: 4).frame(width: 86, height: 86))
            }
            .padding(.bottom, 32)
        case .framingSecond:
            Text("\(countdown)")
                .font(.az(64, .bold)).foregroundStyle(.white)
                .padding(.bottom, 40)
        case .capturing:
            ProgressView().tint(.white).padding(.bottom, 48)
        }
    }

    private func captureSequence() {
        let first = firstSide
        let second = first.toggled
        session.capture { img in
            images[first] = img
            liveSide = second
            phase = .framingSecond
            session.setCamera(second)
            Task {
                for n in stride(from: 2, through: 1, by: -1) {
                    countdown = n
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
                phase = .capturing
                session.capture { img2 in
                    images[second] = img2
                    if let back = images[.back], let front = images[.front] {
                        onCapture(back, front)
                    }
                    dismiss()
                }
            }
        }
    }

    private func requestCameraPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }
}
