import SwiftUI
import AVFoundation
import AudioToolbox

/// ぴこり風インスタントカメラ。
/// 上部の黒い角丸ビュー = ダイナミックアイランドが下に拡張してカメラ映像が映る見た目。
/// 撮影すると白フチのインスタント風に仕上げて返す。
struct InstantCameraView: View {
    var onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var session = InstantCameraSession()
    @State private var authorized = false
    @State private var configured = false
    @State private var format: InstantFormat = .square
    @State private var flashOn = false
    @State private var soundOn = true
    @State private var captureFlash = false

    static var isAvailable: Bool { InstantCameraSession.isAvailable }

    var body: some View {
        GeometryReader { proxy in
            let boxWidth = proxy.size.width * 0.72

            ZStack {
                Color(.systemBackground).ignoresSafeArea()

                VStack(spacing: 24) {
                    previewBox(width: boxWidth)
                    Spacer()
                    formatPills
                    bottomControls
                        .padding(.bottom, 24)
                }
                .padding(.top, 6)

                // 上部コーナー(島の左右):閉じる・シャッター音
                VStack {
                    HStack {
                        cornerButton("xmark") { dismiss() }
                        Spacer()
                        cornerButton(soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill") { soundOn.toggle() }
                    }
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)

                if captureFlash { Color.white.ignoresSafeArea().transition(.opacity) }
            }
        }
        .task {
            authorized = await requestPermission()
            if authorized, !configured { session.configure(); session.start(); configured = true }
        }
        .onDisappear { session.stop() }
    }

    // MARK: - パーツ

    private func previewBox(width boxWidth: CGFloat) -> some View {
        Group {
            if authorized {
                InstantPreview(layer: session.preview)
            } else {
                Color.black.overlay {
                    VStack(spacing: 8) {
                        Image(systemName: "camera.fill").font(.az(28))
                        Text("カメラを許可してください").font(.az(12))
                    }.foregroundStyle(.white)
                }
            }
        }
        .frame(width: boxWidth, height: boxWidth / format.photoAspect)
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .background(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(.black))
        .animation(.snappy, value: format)
    }

    private var formatPills: some View {
        HStack(spacing: 10) {
            ForEach(InstantFormat.allCases) { f in
                Button { format = f } label: {
                    Text(f.label)
                        .font(.az(15, format == f ? .bold : .regular))
                        .foregroundStyle(format == f ? Color.primary : .secondary)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(format == f ? AnyShapeStyle(.background) : AnyShapeStyle(.clear), in: Capsule())
                        .overlay(Capsule().stroke(.quaternary, lineWidth: format == f ? 0 : 0))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(.quaternary, in: Capsule())
    }

    private var bottomControls: some View {
        HStack {
            cornerButton(flashOn ? "bolt.fill" : "bolt.slash.fill") {
                flashOn.toggle()
                session.flashMode = flashOn ? .on : .off
            }
            Spacer()
            cornerButton("arrow.triangle.2.circlepath") { session.flip() }
            Spacer()
            Button { shoot() } label: {
                ZStack {
                    Circle().stroke(.primary, lineWidth: 4).frame(width: 78, height: 78)
                    Circle().fill(.primary).frame(width: 64, height: 64)
                }
            }
            .disabled(!authorized)
        }
        .padding(.horizontal, 36)
    }

    private func cornerButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.az(17, .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
        }
    }

    // MARK: - 撮影

    private func shoot() {
        if soundOn { AudioServicesPlaySystemSound(1108) }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.easeOut(duration: 0.08)) { captureFlash = true }
        session.capture { image in
            withAnimation(.easeIn(duration: 0.15)) { captureFlash = false }
            guard let image else { return }
            let framed = InstantFrame.compose(image, format: format)
            onCapture(framed)
            dismiss()
        }
    }

    private func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }
}

/// プレビュー(layoutSubviews でレイヤーサイズ追従)。
struct InstantPreview: UIViewRepresentable {
    let layer: AVCaptureVideoPreviewLayer
    func makeUIView(context: Context) -> PreviewUIView { PreviewUIView(layer: layer) }
    func updateUIView(_ uiView: PreviewUIView, context: Context) {}

    final class PreviewUIView: UIView {
        let previewLayer: AVCaptureVideoPreviewLayer
        init(layer: AVCaptureVideoPreviewLayer) {
            self.previewLayer = layer
            super.init(frame: .zero)
            previewLayer.videoGravity = .resizeAspectFill
            self.layer.addSublayer(previewLayer)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layoutSubviews() {
            super.layoutSubviews()
            // 暗黙アニメを無効化してframeを即時反映 → SwiftUIの展開アニメに完全一致
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            previewLayer.frame = bounds
            CATransaction.commit()
        }
    }
}
