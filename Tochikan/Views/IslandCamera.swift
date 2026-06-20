import SwiftUI
import AVFoundation
import AudioToolbox

/// ダイナミックアイランド"風"カメラ。
/// 島の真下に島と一体化した黒カプセルを描き、下スワイプで小さな覗き窓ファインダーに展開する。
/// (本物の島は触れないため、前面時に重ねて見せる方式)
struct IslandCamera: View {
    var onCapture: (UIImage) -> Void

    @State private var session = InstantCameraSession()
    @State private var authorized = false
    @State private var configured = false
    @State private var expanded = false
    @State private var captureFlash = false

    static var isAvailable: Bool { InstantCameraSession.isAvailable }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: expanded ? 34 : 19, style: .continuous)
                .fill(.black)

            if expanded {
                if authorized {
                    VStack(spacing: 12) {
                        InstantPreview(layer: session.preview)
                            .frame(width: 200, height: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .overlay(alignment: .topTrailing) {
                                Button { session.flip() } label: {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .font(.caption).foregroundStyle(.white)
                                        .padding(7).background(.black.opacity(0.4), in: Circle())
                                }
                                .padding(6)
                            }
                            .padding(.top, 14)
                        Button { shoot() } label: {
                            Circle().fill(.white).frame(width: 54, height: 54)
                                .overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 3).frame(width: 64, height: 64))
                        }
                        .padding(.bottom, 14)
                    }
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "camera.fill")
                        Text("カメラを許可").font(.caption2)
                    }.foregroundStyle(.white)
                }
            } else {
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.white.opacity(0.8))
            }

            if captureFlash {
                RoundedRectangle(cornerRadius: expanded ? 34 : 19).fill(.white)
            }
        }
        .frame(width: expanded ? 240 : 126, height: expanded ? 290 : 36)
        .padding(.top, 11)   // 島の位置に合わせる
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: expanded)
        .gesture(
            DragGesture(minimumDistance: 6)
                .onEnded { v in
                    if !expanded, v.translation.height > 18 { open() }
                    else if expanded, v.translation.height < -18 { close() }
                }
        )
        .onTapGesture { if !expanded { open() } }
        .task {
            authorized = await requestPermission()
        }
    }

    private func open() {
        expanded = true
        if authorized {
            if !configured { session.configure(); configured = true }
            session.start()
        }
    }

    private func close() {
        expanded = false
        session.stop()
    }

    private func shoot() {
        AudioServicesPlaySystemSound(1108)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.easeOut(duration: 0.08)) { captureFlash = true }
        session.capture { image in
            withAnimation(.easeIn(duration: 0.15)) { captureFlash = false }
            guard let image else { return }
            let framed = InstantFrame.compose(image, format: .square)
            onCapture(framed)
            close()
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
