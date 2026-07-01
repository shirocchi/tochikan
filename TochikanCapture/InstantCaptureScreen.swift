import SwiftUI
import AVFoundation
import AVKit
import AudioToolbox
import LockedCameraCapture
import CoreLocation
import UIKit

/// ロック画面で動く、アプリ本物のフィルムカメラ。
/// 記録フォームと同じ FilmViewfinder / FilmModeBar / FilmCartridgeStrip / FilmGrainBar(共有)を使い、
/// 撮影完了画像(フィルム適用済み)を session.sessionContentURL に書き出す。
struct InstantCaptureScreen: View {
    let session: LockedCameraCaptureSession

    @State private var camera = InstantCameraSession()
    @State private var cameraAuthorized = false
    @State private var cameraConfigured = false
    @State private var filmMode: FilmMode = .film
    @State private var filmPreset: FilmPreset = .standard
    @State private var filmGrainAmount = FilmPreset.defaultGrainAmount
    @State private var asciiFrame = ""
    @State private var ditherPreviewFrame: UIImage?
    @State private var viewfinderAspect: CGFloat = VisitPhotoLayout.photoAspectRatio
    @State private var captureFlash = false
    @State private var location = CaptureLocationProvider()

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()

            VStack(spacing: 12) {
                FilmViewfinder(
                    camera: camera,
                    cameraAuthorized: cameraAuthorized,
                    filmPreset: filmPreset,
                    filmGrainAmount: filmGrainAmount,
                    asciiFrame: asciiFrame,
                    ditherPreviewFrame: ditherPreviewFrame,
                    cornerRadius: 28
                )
                .aspectRatio(VisitPhotoLayout.photoAspectRatio, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .padding(.horizontal, 14)
                .padding(.top, 12)

                Spacer(minLength: 8)

                VStack(spacing: 8) {
                    FilmModeBar(filmMode: filmMode) { selectMode($0) }
                    FilmCartridgeStrip(filmMode: filmMode, filmPreset: filmPreset) { selectPreset($0) }
                    FilmGrainBar(isDithered: filmPreset.isDithered, amount: filmGrainAmount) { setGrain($0) }
                }
                .padding(.horizontal, 24)

                HStack {
                    iconButton("arrow.triangle.2.circlepath") { camera.flip() }
                    Spacer()
                    shutterButton
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }

            if captureFlash { Color.white.ignoresSafeArea() }
        }
        .onPreferenceChange(ViewfinderAspectPreferenceKey.self) { aspect in
            if aspect.isFinite, aspect > 0.2 { viewfinderAspect = aspect }
        }
        .task { await setup() }
        .onCameraCaptureEvent(
            isEnabled: true,
            primaryAction: { event in if event.phase == .ended { shoot() } },
            secondaryAction: { event in if event.phase == .ended { cyclePreset() } }
        )
        .onDisappear { camera.stop() }
        .statusBarHidden(true)
    }

    private var shutterButton: some View {
        Button { shoot() } label: {
            ZStack {
                Circle().stroke(.primary, lineWidth: 4).frame(width: 72, height: 72)
                Circle().fill(.primary).frame(width: 58, height: 58)
            }
        }
    }

    private func iconButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.az(20))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
        }
    }

    // MARK: - セットアップ

    private func setup() async {
        AppFont.register()
        cameraAuthorized = await requestCameraPermission()
        guard cameraAuthorized else { return }
        camera.onFilmPresetChange = { preset in
            Task { @MainActor in
                filmMode = FilmMode.mode(for: preset)
                filmPreset = preset
                if preset != .ascii { asciiFrame = "" }
                ditherPreviewFrame = nil
            }
        }
        camera.onAsciiFrameChange = { frame in Task { @MainActor in asciiFrame = frame } }
        camera.onDitherPreviewFrameChange = { image in Task { @MainActor in ditherPreviewFrame = image } }
        camera.setFilmGrainAmount(filmGrainAmount)
        camera.setFilmPreset(filmPreset)
        if !cameraConfigured {
            camera.configure()
            cameraConfigured = true
        }
        camera.start()
    }

    private func requestCameraPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    // MARK: - フィルム選択

    private func selectMode(_ mode: FilmMode) {
        let next = mode.contains(filmPreset) ? filmPreset : mode.presets[0]
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            filmMode = mode
            filmPreset = next
        }
        if next != .ascii { asciiFrame = "" }
        ditherPreviewFrame = nil
        camera.setFilmPreset(next)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func selectPreset(_ preset: FilmPreset) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            filmMode = FilmMode.mode(for: preset)
            filmPreset = preset
        }
        if preset != .ascii { asciiFrame = "" }
        ditherPreviewFrame = nil
        camera.setFilmPreset(preset)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func cyclePreset() {
        let presets = filmMode.presets
        if let i = presets.firstIndex(of: filmPreset) {
            selectPreset(presets[(i + 1) % presets.count])
        } else if let first = presets.first {
            selectPreset(first)
        }
    }

    private func setGrain(_ amount: Double) {
        let clamped = min(1, max(0, amount))
        filmGrainAmount = clamped
        ditherPreviewFrame = nil
        camera.setFilmGrainAmount(clamped)
    }

    // MARK: - 撮影 → 保存

    private func shoot() {
        AudioServicesPlaySystemSound(1108)
        withAnimation(.easeOut(duration: 0.08)) { captureFlash = true }
        let preset = filmPreset
        let grain = filmGrainAmount
        let aspect = viewfinderAspect.isFinite && viewfinderAspect > 0.2
            ? min(max(viewfinderAspect, 0.35), 2.5)
            : VisitPhotoLayout.photoAspectRatio
        camera.capture { image in
            withAnimation(.easeIn(duration: 0.15)) { captureFlash = false }
            guard let image else { return }
            let visible = ImageProcessing.croppedToAspectFill(image, aspectRatio: aspect)
            let rendered = preset.render(visible, grainAmount: grain)
            save(rendered)
        }
    }

    private func save(_ image: UIImage) {
        guard let data = image.jpegData(compressionQuality: 0.9) else { return }
        let dir = session.sessionContentURL
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let id = UUID().uuidString
        try? data.write(to: dir.appendingPathComponent("\(id).jpg"), options: .atomic)

        var meta: [String: Any] = ["date": Date().timeIntervalSince1970]
        if let loc = location.last {
            meta["lat"] = loc.coordinate.latitude
            meta["lon"] = loc.coordinate.longitude
        }
        if let json = try? JSONSerialization.data(withJSONObject: meta) {
            try? json.write(to: dir.appendingPathComponent("\(id).json"), options: .atomic)
        }
    }
}

/// ベストエフォートの現在地取得(撮影位置のサイドカー用)。
final class CaptureLocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    nonisolated(unsafe) var last: CLLocation?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        last = locations.last
    }
}
